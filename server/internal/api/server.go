package api

import (
	"context"
	"database/sql"
	"database/sql/driver"
	"encoding/json"
	"fmt"
	"net/http"
	"net/url"
	"sync"
	"time"

	"modernc.org/sqlite"
)

type Config struct {
	DatabasePath           string
	DemoCode               string
	SimulatedBilling       bool
	Analyzer               Analyzer
	ModelName              string
	AllowedWebOrigin       string
	SupabaseURL            string
	SupabasePublishableKey string
	SupabaseHTTPClient     *http.Client
}

type Server struct {
	db         *sql.DB
	config     Config
	mux        *http.ServeMux
	supabase   *supabaseAuth
	jobsMu     sync.Mutex
	jobs       sync.WaitGroup
	closing    bool
	jobContext context.Context
	cancelJobs context.CancelFunc
	reportGate chan struct{}
}

type configuredConnector struct{ driver.Connector }

func (c configuredConnector) Connect(ctx context.Context) (driver.Conn, error) {
	conn, err := c.Connector.Connect(ctx)
	if err != nil {
		return nil, err
	}
	execer, ok := conn.(driver.ExecerContext)
	if !ok {
		conn.Close()
		return nil, fmt.Errorf("SQLite connection does not support context-aware setup")
	}
	for _, statement := range []string{"PRAGMA foreign_keys = ON", "PRAGMA busy_timeout = 5000"} {
		if _, err = execer.ExecContext(ctx, statement, nil); err != nil {
			conn.Close()
			return nil, err
		}
	}
	return conn, nil
}

func New(config Config) (*Server, error) {
	if config.DatabasePath == "" {
		return nil, fmt.Errorf("database path is required")
	}
	if config.AllowedWebOrigin != "" {
		origin, err := url.Parse(config.AllowedWebOrigin)
		if err != nil || (origin.Scheme != "http" && origin.Scheme != "https") || origin.Hostname() == "" || origin.User != nil || origin.Path != "" || origin.RawQuery != "" || origin.Fragment != "" || origin.ForceQuery {
			return nil, fmt.Errorf("invalid web origin")
		}
	}
	supabase, err := newSupabaseAuth(config)
	if err != nil {
		return nil, err
	}
	connector, err := sqlite.NewConnector(config.DatabasePath)
	if err != nil {
		return nil, err
	}
	db := sql.OpenDB(configuredConnector{Connector: connector})
	// SQLite writes are serialized for this single-process server.
	db.SetMaxOpenConns(1)
	db.SetMaxIdleConns(1)
	db.SetConnMaxLifetime(0 * time.Second)
	for _, statement := range []string{"PRAGMA journal_mode = WAL"} {
		if _, err = db.Exec(statement); err != nil {
			db.Close()
			return nil, err
		}
	}
	if _, err = db.Exec(schema); err != nil {
		db.Close()
		return nil, err
	}
	jobContext, cancelJobs := context.WithCancel(context.Background())
	s := &Server{db: db, config: config, mux: http.NewServeMux(), supabase: supabase, jobContext: jobContext, cancelJobs: cancelJobs, reportGate: make(chan struct{}, 1)}
	s.mux.HandleFunc("GET /health", func(w http.ResponseWriter, r *http.Request) {
		writeJSON(w, http.StatusOK, map[string]string{"status": "ok"})
	})
	s.mux.HandleFunc("POST /v1/sessions/demo", s.demoSession)
	s.mux.HandleFunc("POST /v1/sessions/supabase", s.supabaseSession)
	s.mux.HandleFunc("POST /v1/sessions/child", s.childDeviceSession)
	s.mux.HandleFunc("GET /v1/me", s.me)
	s.mux.HandleFunc("GET /v1/me/subscription", s.getSubscription)
	s.mux.HandleFunc("GET /v1/billing/plans", s.getBillingPlans)
	s.mux.HandleFunc("POST /v1/billing/demo-checkout", s.demoCheckout)
	s.mux.HandleFunc("POST /v1/billing/cancel", s.cancelSubscription)
	s.mux.HandleFunc("PUT /v1/me/consent", s.updateConsent)
	s.mux.HandleFunc("POST /v1/families", s.createFamily)
	s.mux.HandleFunc("POST /v1/families/{familyID}/invites", s.createInvite)
	s.mux.HandleFunc("POST /v1/families/join", s.joinFamily)
	s.mux.HandleFunc("POST /v1/activity/batches", s.uploadActivity)
	s.mux.HandleFunc("GET /v1/children/{childID}/usage", s.getUsage)
	s.mux.HandleFunc("PUT /v1/children/{childID}/usage-goals", s.setUsageGoal)
	s.mux.HandleFunc("GET /v1/children/{childID}/usage-goals", s.getUsageGoals)
	s.mux.HandleFunc("PUT /v1/children/{childID}/app-policies", s.setAppPolicy)
	s.mux.HandleFunc("GET /v1/children/{childID}/app-policies", s.getParentAppPolicies)
	s.mux.HandleFunc("GET /v1/me/app-policies", s.getChildAppPolicies)
	s.mux.HandleFunc("DELETE /v1/me/activity-data", s.deleteActivity)
	s.mux.HandleFunc("GET /v1/posts", s.listPosts)
	s.mux.HandleFunc("POST /v1/posts", s.createPost)
	s.mux.HandleFunc("GET /v1/posts/{postID}", s.getPost)
	s.mux.HandleFunc("POST /v1/posts/{postID}/comments", s.createComment)
	s.mux.HandleFunc("POST /v1/posts/{postID}/reports", s.submitModeration)
	s.mux.HandleFunc("POST /v1/posts/{postID}/comments/{commentID}/reports", s.submitModeration)
	s.mux.HandleFunc("GET /v1/reports/multi-child", s.multiChildReport)
	s.mux.HandleFunc("GET /v1/children/{childID}/reports/extended", s.extendedReport)
	s.mux.HandleFunc("POST /v1/children/{childID}/reports", s.createReport)
	s.mux.HandleFunc("GET /v1/children/{childID}/reports/latest", s.latestReport)
	if err := s.resumeReports(); err != nil {
		cancelJobs()
		db.Close()
		return nil, err
	}
	return s, nil
}

func (s *Server) ServeHTTP(w http.ResponseWriter, r *http.Request) {
	origin := r.Header.Get("Origin")
	if s.config.AllowedWebOrigin != "" {
		w.Header().Add("Vary", "Origin")
	}
	allowed := origin != "" && origin == s.config.AllowedWebOrigin
	if allowed {
		w.Header().Set("Access-Control-Allow-Origin", origin)
	}
	if r.Method == http.MethodOptions && origin != "" && r.Header.Get("Access-Control-Request-Method") != "" {
		w.Header().Add("Vary", "Access-Control-Request-Method")
		w.Header().Add("Vary", "Access-Control-Request-Headers")
		method := r.Header.Get("Access-Control-Request-Method")
		if !allowed || (method != http.MethodGet && method != http.MethodPost && method != http.MethodPut && method != http.MethodDelete) {
			w.WriteHeader(http.StatusForbidden)
			return
		}
		w.Header().Set("Access-Control-Allow-Methods", "GET, POST, PUT, DELETE")
		w.Header().Set("Access-Control-Allow-Headers", "Authorization, Content-Type, Idempotency-Key")
		w.WriteHeader(http.StatusNoContent)
		return
	}
	s.mux.ServeHTTP(w, r)
}
func (s *Server) Close() error {
	s.jobsMu.Lock()
	s.closing = true
	s.cancelJobs()
	s.jobsMu.Unlock()
	s.jobs.Wait()
	return s.db.Close()
}

func writeJSON(w http.ResponseWriter, status int, value any) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(value)
}
