package api

import (
	"crypto/rand"
	"crypto/sha256"
	"crypto/subtle"
	"encoding/hex"
	"encoding/json"
	"errors"
	"io"
	"net"
	"net/http"
	"strings"
	"time"
)

const schema = `
CREATE TABLE IF NOT EXISTS users (id TEXT PRIMARY KEY, role TEXT NOT NULL, created_at TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS sessions (token_hash TEXT PRIMARY KEY, user_id TEXT NOT NULL REFERENCES users(id), expires_at TEXT NOT NULL, revoked_at TEXT);
CREATE TABLE IF NOT EXISTS demo_attempts (client TEXT NOT NULL, attempted_at TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS families (id TEXT PRIMARY KEY, created_at TEXT NOT NULL, region_code TEXT);
CREATE TABLE IF NOT EXISTS family_members (family_id TEXT NOT NULL REFERENCES families(id), user_id TEXT NOT NULL UNIQUE REFERENCES users(id), role TEXT NOT NULL, PRIMARY KEY(family_id,user_id));
CREATE TABLE IF NOT EXISTS invites (code_hash TEXT PRIMARY KEY, family_id TEXT NOT NULL REFERENCES families(id), issuer_id TEXT NOT NULL REFERENCES users(id), expires_at TEXT NOT NULL, used_at TEXT);
CREATE TABLE IF NOT EXISTS consents (child_id TEXT PRIMARY KEY REFERENCES users(id), family_id TEXT NOT NULL REFERENCES families(id), version TEXT NOT NULL, scopes TEXT NOT NULL, enabled INTEGER NOT NULL);
CREATE TABLE IF NOT EXISTS invite_attempts (client TEXT NOT NULL, attempted_at TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS activity_batches (child_id TEXT NOT NULL REFERENCES users(id), batch_id TEXT NOT NULL, payload_hash TEXT NOT NULL, received_at TEXT NOT NULL, PRIMARY KEY(child_id,batch_id));
CREATE TABLE IF NOT EXISTS usage_daily (child_id TEXT NOT NULL REFERENCES users(id), source TEXT NOT NULL, local_date TEXT NOT NULL, app_key TEXT NOT NULL, data TEXT NOT NULL, PRIMARY KEY(child_id,source,local_date,app_key));
CREATE TABLE IF NOT EXISTS usage_goals (child_id TEXT NOT NULL REFERENCES users(id), app_key TEXT NOT NULL, daily_limit_ms INTEGER NOT NULL, PRIMARY KEY(child_id,app_key));
CREATE TABLE IF NOT EXISTS reports (child_id TEXT NOT NULL REFERENCES users(id), source TEXT NOT NULL, input_hash TEXT NOT NULL, report_json TEXT NOT NULL, stale INTEGER NOT NULL DEFAULT 0, PRIMARY KEY(child_id,source));
CREATE TABLE IF NOT EXISTS model_calls (family_id TEXT NOT NULL REFERENCES families(id), called_at TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS report_jobs (child_id TEXT NOT NULL REFERENCES users(id), source TEXT NOT NULL, job_id TEXT NOT NULL, period_end TEXT NOT NULL, status TEXT NOT NULL, PRIMARY KEY(child_id,source));
`

type user struct{ ID, Role string }

func randomToken() (string, error) {
	buf := make([]byte, 32)
	if _, err := rand.Read(buf); err != nil {
		return "", err
	}
	return hex.EncodeToString(buf), nil
}

func hashed(s string) string { sum := sha256.Sum256([]byte(s)); return hex.EncodeToString(sum[:]) }

func writeError(w http.ResponseWriter, status int, code string) {
	id, err := randomToken()
	if err != nil {
		id = "unavailable"
	}
	writeJSON(w, status, map[string]any{"error": map[string]string{"code": code, "message": code, "requestId": id}})
}

func decode(w http.ResponseWriter, r *http.Request, dst any) bool {
	r.Body = http.MaxBytesReader(w, r.Body, 128*1024)
	d := json.NewDecoder(r.Body)
	d.DisallowUnknownFields()
	if err := d.Decode(dst); err != nil {
		decodeError(w, err)
		return false
	}
	var extra any
	if err := d.Decode(&extra); err != io.EOF {
		decodeError(w, err)
		return false
	}
	return true
}

func decodeError(w http.ResponseWriter, err error) {
	var tooLarge *http.MaxBytesError
	if errors.As(err, &tooLarge) {
		writeError(w, 413, "INVALID_REQUEST")
		return
	}
	writeError(w, 422, "INVALID_REQUEST")
}

func (s *Server) demoSession(w http.ResponseWriter, r *http.Request) {
	if s.config.DemoCode == "" {
		writeError(w, 404, "NOT_FOUND")
		return
	}
	var body struct {
		Role string `json:"role"`
		Code string `json:"demo_access_code"`
	}
	if !decode(w, r, &body) {
		return
	}
	if body.Role != "parent" && body.Role != "child" && body.Role != "admin" {
		writeError(w, 422, "INVALID_REQUEST")
		return
	}
	client, _, err := net.SplitHostPort(r.RemoteAddr)
	if err != nil {
		client = r.RemoteAddr
	}
	now := time.Now().UTC()
	tx, err := s.db.BeginTx(r.Context(), nil)
	if err != nil {
		writeError(w, 500, "INTERNAL_ERROR")
		return
	}
	defer tx.Rollback()
	cutoff := now.Add(-10 * time.Minute).Format(time.RFC3339Nano)
	if _, err = tx.ExecContext(r.Context(), "DELETE FROM demo_attempts WHERE attempted_at < ?", cutoff); err != nil {
		writeError(w, 500, "INTERNAL_ERROR")
		return
	}
	var attempts int
	if err = tx.QueryRowContext(r.Context(), "SELECT count(*) FROM demo_attempts WHERE client = ?", client).Scan(&attempts); err != nil {
		writeError(w, 500, "INTERNAL_ERROR")
		return
	}
	if attempts >= 10 {
		writeError(w, 429, "RATE_LIMITED")
		return
	}
	actual, expected := sha256.Sum256([]byte(body.Code)), sha256.Sum256([]byte(s.config.DemoCode))
	if subtle.ConstantTimeCompare(actual[:], expected[:]) != 1 {
		if _, err = tx.ExecContext(r.Context(), "INSERT INTO demo_attempts VALUES (?, ?)", client, now.Format(time.RFC3339Nano)); err != nil {
			writeError(w, 500, "INTERNAL_ERROR")
			return
		}
		if err = tx.Commit(); err != nil {
			writeError(w, 500, "INTERNAL_ERROR")
			return
		}
		writeError(w, 401, "UNAUTHENTICATED")
		return
	}
	userID, err := randomToken()
	if err != nil {
		writeError(w, 500, "INTERNAL_ERROR")
		return
	}
	token, err := randomToken()
	if err != nil {
		writeError(w, 500, "INTERNAL_ERROR")
		return
	}
	expires := now.Add(8 * time.Hour).Format(time.RFC3339Nano)
	if _, err = tx.ExecContext(r.Context(), "INSERT INTO users VALUES (?, ?, ?)", userID, body.Role, now.Format(time.RFC3339Nano)); err != nil {
		writeError(w, 500, "INTERNAL_ERROR")
		return
	}
	if _, err = tx.ExecContext(r.Context(), "INSERT INTO sessions VALUES (?, ?, ?, NULL)", hashed(token), userID, expires); err != nil {
		writeError(w, 500, "INTERNAL_ERROR")
		return
	}
	if err = tx.Commit(); err != nil {
		writeError(w, 500, "INTERNAL_ERROR")
		return
	}
	writeJSON(w, 200, map[string]any{"token": token, "user": map[string]string{"id": userID, "role": body.Role}, "expiresAt": expires})
}

func (s *Server) authenticate(w http.ResponseWriter, r *http.Request) (user, bool) {
	var u user
	scheme, token, found := strings.Cut(r.Header.Get("Authorization"), " ")
	if !found || !strings.EqualFold(scheme, "Bearer") || token == "" {
		writeError(w, 401, "UNAUTHENTICATED")
		return u, false
	}
	var expires string
	err := s.db.QueryRowContext(r.Context(), `SELECT u.id, u.role, s.expires_at FROM sessions s
		JOIN users u ON u.id=s.user_id WHERE s.token_hash=? AND s.revoked_at IS NULL`, hashed(token)).Scan(&u.ID, &u.Role, &expires)
	if err != nil {
		writeError(w, 401, "UNAUTHENTICATED")
		return user{}, false
	}
	deadline, err := time.Parse(time.RFC3339Nano, expires)
	if err != nil || !deadline.After(time.Now()) {
		writeError(w, 401, "UNAUTHENTICATED")
		return user{}, false
	}
	return u, true
}

func (s *Server) me(w http.ResponseWriter, r *http.Request) {
	u, ok := s.authenticate(w, r)
	if !ok {
		return
	}
	var familyID string
	var family any
	if err := s.db.QueryRowContext(r.Context(), "SELECT family_id FROM family_members WHERE user_id = ?", u.ID).Scan(&familyID); err == nil {
		family = map[string]string{"id": familyID}
	}
	scopes := []string{}
	var stored string
	var enabled bool
	if err := s.db.QueryRowContext(r.Context(), "SELECT scopes, enabled FROM consents WHERE child_id = ?", u.ID).Scan(&stored, &enabled); err == nil && enabled {
		if json.Unmarshal([]byte(stored), &scopes) != nil {
			writeError(w, 500, "INTERNAL_ERROR")
			return
		}
	}
	writeJSON(w, 200, map[string]any{"id": u.ID, "role": u.Role, "family": family, "scopes": scopes, "capabilities": map[string]any{}})
}
