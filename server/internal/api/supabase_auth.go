package api

import (
	"context"
	"encoding/base64"
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"net/url"
	"regexp"
	"strings"
	"time"
)

type supabaseAuth struct {
	usersURL string
	apiKey   string
	client   http.Client
}

type supabaseUser struct {
	ID          string `json:"id"`
	Role        string `json:"role"`
	IsAnonymous bool   `json:"is_anonymous"`
	AppMetadata struct {
		Role string `json:"role"`
	} `json:"app_metadata"`
}

var supabaseUserID = regexp.MustCompile(`^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$`)

func newSupabaseAuth(config Config) (*supabaseAuth, error) {
	if config.SupabaseURL == "" && config.SupabasePublishableKey == "" {
		return nil, nil
	}
	origin, err := url.Parse(config.SupabaseURL)
	if err != nil || origin.Scheme != "https" || origin.Hostname() == "" ||
		origin.User != nil || (origin.Path != "" && origin.Path != "/") ||
		origin.RawQuery != "" || origin.ForceQuery || origin.Fragment != "" {
		return nil, errors.New("ICARE_SUPABASE_URL must be an HTTPS project origin")
	}
	keyData, ok := strings.CutPrefix(config.SupabasePublishableKey, "sb_publishable_")
	if !ok || keyData == "" || strings.ContainsAny(keyData, " \t\r\n") {
		return nil, errors.New("ICARE_SUPABASE_PUBLISHABLE_KEY must be a Supabase publishable key")
	}
	origin.Path = "/auth/v1/user"
	origin.RawPath = ""
	client := http.Client{}
	if config.SupabaseHTTPClient != nil {
		client.Transport = config.SupabaseHTTPClient.Transport
	}
	client.CheckRedirect = func(_ *http.Request, _ []*http.Request) error {
		return http.ErrUseLastResponse
	}
	return &supabaseAuth{
		usersURL: origin.String(),
		apiKey:   config.SupabasePublishableKey,
		client:   client,
	}, nil
}

func (s *supabaseAuth) lookupUser(ctx context.Context, token string) (supabaseUser, int, error) {
	var account supabaseUser
	ctx, cancel := context.WithTimeout(ctx, 5*time.Second)
	defer cancel()

	req, err := http.NewRequestWithContext(ctx, http.MethodGet, s.usersURL, nil)
	if err != nil {
		return account, 0, err
	}
	req.Header.Set("Authorization", "Bearer "+token)
	req.Header.Set("apikey", s.apiKey)
	res, err := s.client.Do(req)
	if err != nil {
		return account, 0, err
	}
	defer res.Body.Close()
	if res.StatusCode != http.StatusOK {
		return account, res.StatusCode, nil
	}
	err = json.NewDecoder(io.LimitReader(res.Body, 1024*1024)).Decode(&account)
	return account, res.StatusCode, err
}

func supabaseTokenExpiry(token string) (time.Time, error) {
	if len(token) > 16*1024 {
		return time.Time{}, errors.New("access token exceeds size limit")
	}
	parts := strings.Split(token, ".")
	if len(parts) != 3 || parts[0] == "" || parts[2] == "" {
		return time.Time{}, errors.New("invalid access token structure")
	}
	payload, err := base64.RawURLEncoding.DecodeString(parts[1])
	if err != nil {
		return time.Time{}, err
	}
	var claims struct {
		Expires int64 `json:"exp"`
	}
	if err = json.Unmarshal(payload, &claims); err != nil || claims.Expires <= 0 {
		return time.Time{}, errors.New("invalid access token expiration")
	}
	return time.Unix(claims.Expires, 0).UTC(), nil
}

func (s *Server) supabaseSession(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	if s.supabase == nil {
		writeError(w, http.StatusServiceUnavailable, "AUTH_SERVICE_UNAVAILABLE")
		return
	}
	scheme, token, found := strings.Cut(r.Header.Get("Authorization"), " ")
	if !found || !strings.EqualFold(scheme, "Bearer") || strings.ContainsAny(token, " \t\r\n") {
		writeError(w, http.StatusUnauthorized, "UNAUTHENTICATED")
		return
	}

	// The JWT deadline is only a lifetime bound. Account and role come from
	// the trusted Auth server after it authenticates the same access token.
	deadline, err := supabaseTokenExpiry(token)
	if err != nil || !deadline.After(time.Now()) {
		writeError(w, http.StatusUnauthorized, "UNAUTHENTICATED")
		return
	}
	account, status, err := s.supabase.lookupUser(r.Context(), token)
	if err != nil {
		writeError(w, http.StatusServiceUnavailable, "AUTH_SERVICE_UNAVAILABLE")
		return
	}
	switch status {
	case http.StatusOK:
	case http.StatusUnauthorized, http.StatusForbidden:
		writeError(w, http.StatusUnauthorized, "UNAUTHENTICATED")
		return
	case http.StatusTooManyRequests:
		writeError(w, http.StatusTooManyRequests, "RATE_LIMITED")
		return
	default:
		writeError(w, http.StatusServiceUnavailable, "AUTH_SERVICE_UNAVAILABLE")
		return
	}
	if !supabaseUserID.MatchString(account.ID) {
		writeError(w, http.StatusServiceUnavailable, "AUTH_SERVICE_UNAVAILABLE")
		return
	}
	if account.Role != "authenticated" || account.IsAnonymous || account.AppMetadata.Role != "user" {
		writeError(w, http.StatusForbidden, "FORBIDDEN")
		return
	}
	now := time.Now().UTC()
	if !deadline.After(now) {
		writeError(w, http.StatusUnauthorized, "UNAUTHENTICATED")
		return
	}
	if maxDeadline := now.Add(time.Hour); deadline.After(maxDeadline) {
		deadline = maxDeadline
	}
	s.issueSupabaseParentSession(w, r, account.ID, now, deadline)
}

func (s *Server) issueSupabaseParentSession(w http.ResponseWriter, r *http.Request, supabaseID string, now, deadline time.Time) {
	ctx := r.Context()
	tx, err := s.db.BeginTx(ctx, nil)
	if err != nil {
		writeError(w, http.StatusInternalServerError, "INTERNAL_ERROR")
		return
	}
	defer tx.Rollback()

	parent := user{ID: hashed("supabase:" + supabaseID), Role: "parent"}
	timestamp := now.Format(time.RFC3339Nano)
	_, err = tx.ExecContext(ctx, `INSERT INTO users (id, role, created_at)
		VALUES (?, ?, ?) ON CONFLICT (id) DO NOTHING`, parent.ID, parent.Role, timestamp)
	if err != nil {
		writeError(w, http.StatusInternalServerError, "INTERNAL_ERROR")
		return
	}
	var role, state string
	err = tx.QueryRowContext(ctx, `SELECT u.role, COALESCE(m.status, 'active')
		FROM users u LEFT JOIN member_state m ON m.user_id=u.id
		WHERE u.id=?`, parent.ID).Scan(&role, &state)
	if err != nil {
		writeError(w, http.StatusInternalServerError, "INTERNAL_ERROR")
		return
	}
	if role != parent.Role || state != "active" {
		writeError(w, http.StatusForbidden, "ACCOUNT_UNAVAILABLE")
		return
	}
	_, err = tx.ExecContext(ctx, "DELETE FROM sessions WHERE user_id=? AND expires_at < ?", parent.ID, timestamp)
	if err != nil {
		writeError(w, http.StatusInternalServerError, "INTERNAL_ERROR")
		return
	}
	session, err := issueSession(ctx, tx, parent, deadline)
	if err != nil {
		writeError(w, http.StatusInternalServerError, "INTERNAL_ERROR")
		return
	}
	if err = tx.Commit(); err != nil {
		writeError(w, http.StatusInternalServerError, "INTERNAL_ERROR")
		return
	}
	writeJSON(w, http.StatusOK, session)
}
