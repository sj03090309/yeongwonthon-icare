package api

import (
	"context"
	"database/sql"
	"encoding/json"
	"fmt"
	"net/http"
	"sync"
	"time"

	_ "modernc.org/sqlite"
)

type Config struct {
	DatabasePath string
	DemoCode     string
	Analyzer     Analyzer
	ModelVersion string
}

type Server struct {
	db         *sql.DB
	config     Config
	mux        *http.ServeMux
	jobsMu     sync.Mutex
	jobs       sync.WaitGroup
	closing    bool
	jobContext context.Context
	cancelJobs context.CancelFunc
	reportGate chan struct{}
}

func New(config Config) (*Server, error) {
	if config.DatabasePath == "" {
		return nil, fmt.Errorf("database path is required")
	}
	db, err := sql.Open("sqlite", config.DatabasePath)
	if err != nil {
		return nil, err
	}
	// Keep connection-scoped PRAGMAs consistent for this single-process SQLite server.
	db.SetMaxOpenConns(1)
	db.SetMaxIdleConns(1)
	db.SetConnMaxLifetime(0 * time.Second)
	for _, statement := range []string{"PRAGMA foreign_keys = ON", "PRAGMA journal_mode = WAL", "PRAGMA busy_timeout = 5000"} {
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
	s := &Server{db: db, config: config, mux: http.NewServeMux(), jobContext: jobContext, cancelJobs: cancelJobs, reportGate: make(chan struct{}, 1)}
	s.mux.HandleFunc("GET /health", func(w http.ResponseWriter, r *http.Request) {
		writeJSON(w, http.StatusOK, map[string]string{"status": "ok"})
	})
	s.mux.HandleFunc("POST /v1/sessions/demo", s.demoSession)
	s.mux.HandleFunc("GET /v1/me", s.me)
	s.mux.HandleFunc("PUT /v1/me/consent", s.updateConsent)
	s.mux.HandleFunc("POST /v1/families", s.createFamily)
	s.mux.HandleFunc("POST /v1/families/{familyID}/invites", s.createInvite)
	s.mux.HandleFunc("POST /v1/families/join", s.joinFamily)
	s.mux.HandleFunc("POST /v1/activity/batches", s.uploadActivity)
	s.mux.HandleFunc("GET /v1/children/{childID}/usage", s.getUsage)
	s.mux.HandleFunc("PUT /v1/children/{childID}/usage-goals", s.setUsageGoal)
	s.mux.HandleFunc("DELETE /v1/me/activity-data", s.deleteActivity)
	s.mux.HandleFunc("GET /v1/posts", s.listPosts)
	s.mux.HandleFunc("GET /v1/posts/{postID}", s.getPost)
	s.mux.HandleFunc("POST /v1/posts/{postID}/reports", s.submitModeration)
	s.mux.HandleFunc("POST /v1/posts/{postID}/comments/{commentID}/reports", s.submitModeration)
	s.mux.HandleFunc("POST /v1/children/{childID}/reports", s.createReport)
	s.mux.HandleFunc("GET /v1/children/{childID}/reports/latest", s.latestReport)
	if err := s.resumeReports(); err != nil {
		cancelJobs()
		db.Close()
		return nil, err
	}
	return s, nil
}

func (s *Server) ServeHTTP(w http.ResponseWriter, r *http.Request) { s.mux.ServeHTTP(w, r) }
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
