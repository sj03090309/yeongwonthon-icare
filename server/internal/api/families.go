package api

import (
	"database/sql"
	"encoding/json"
	"net"
	"net/http"
	"strings"
	"time"
	"unicode"
	"unicode/utf8"
)

func (s *Server) role(w http.ResponseWriter, r *http.Request, role string) (user, bool) {
	u, ok := s.authenticate(w, r)
	if !ok {
		return u, false
	}
	if u.Role != role {
		writeError(w, 403, "FORBIDDEN")
		return user{}, false
	}
	return u, true
}

func (s *Server) createFamily(w http.ResponseWriter, r *http.Request) {
	u, ok := s.role(w, r, "parent")
	if !ok {
		return
	}
	var body struct {
		Alias      string `json:"alias"`
		RegionCode string `json:"regionCode"`
	}
	if !decode(w, r, &body) {
		return
	}
	if len(body.Alias) > 100 || len(body.RegionCode) > 50 {
		writeError(w, 422, "INVALID_REQUEST")
		return
	}
	id, err := randomToken()
	if err != nil {
		writeError(w, 500, "INTERNAL_ERROR")
		return
	}
	tx, err := s.db.BeginTx(r.Context(), nil)
	if err != nil {
		writeError(w, 500, "INTERNAL_ERROR")
		return
	}
	defer tx.Rollback()
	var existing string
	err = tx.QueryRowContext(r.Context(), "SELECT family_id FROM family_members WHERE user_id=?", u.ID).Scan(&existing)
	if err == nil {
		writeError(w, 409, "CONFLICT")
		return
	}
	if err != sql.ErrNoRows {
		writeError(w, 500, "INTERNAL_ERROR")
		return
	}
	if _, err = tx.ExecContext(r.Context(), "INSERT INTO families VALUES(?,?,?)", id, time.Now().UTC().Format(time.RFC3339Nano), body.RegionCode); err != nil {
		writeError(w, 500, "INTERNAL_ERROR")
		return
	}
	if _, err = tx.ExecContext(r.Context(), "INSERT INTO family_members VALUES(?,?,?)", id, u.ID, "parent"); err != nil {
		writeError(w, 500, "INTERNAL_ERROR")
		return
	}
	if err = tx.Commit(); err != nil {
		writeError(w, 500, "INTERNAL_ERROR")
		return
	}
	writeJSON(w, 200, map[string]string{"familyId": id})
}

func (s *Server) createInvite(w http.ResponseWriter, r *http.Request) {
	u, ok := s.role(w, r, "parent")
	if !ok {
		return
	}
	family := r.PathValue("familyID")
	var found int
	if err := s.db.QueryRowContext(r.Context(), "SELECT 1 FROM family_members WHERE family_id=? AND user_id=? AND role='parent'", family, u.ID).Scan(&found); err != nil {
		writeError(w, 403, "FORBIDDEN")
		return
	}
	code, err := randomToken()
	if err != nil {
		writeError(w, 500, "INTERNAL_ERROR")
		return
	}
	expires := time.Now().UTC().Add(10 * time.Minute).Format(time.RFC3339Nano)
	if _, err = s.db.ExecContext(r.Context(), "INSERT INTO invites VALUES(?,?,?,?,NULL)", hashed(code), family, u.ID, expires); err != nil {
		writeError(w, 500, "INTERNAL_ERROR")
		return
	}
	writeJSON(w, 200, map[string]string{"code": code, "expiresAt": expires})
}

func validScopes(scopes []string) bool {
	return len(scopes) == 0 || (len(scopes) == 1 && scopes[0] == "usage")
}

func (s *Server) joinFamily(w http.ResponseWriter, r *http.Request) {
	u, ok := s.role(w, r, "child")
	if !ok {
		return
	}
	var body struct {
		Code        string   `json:"code"`
		Version     string   `json:"consentVersion"`
		Scopes      []string `json:"scopes"`
		DisplayName string   `json:"displayName"`
	}
	if !decode(w, r, &body) {
		return
	}
	if body.Code == "" || len(body.Code) > 200 || body.Version == "" || len(body.Version) > 100 || !validScopes(body.Scopes) {
		writeError(w, 422, "INVALID_REQUEST")
		return
	}
	body.DisplayName = strings.TrimSpace(body.DisplayName)
	if utf8.RuneCountInString(body.DisplayName) > 30 || strings.IndexFunc(body.DisplayName, unicode.IsControl) >= 0 {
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
	if _, err = tx.ExecContext(r.Context(), "DELETE FROM invite_attempts WHERE attempted_at < ?", now.Add(-10*time.Minute).Format(time.RFC3339Nano)); err != nil {
		writeError(w, 500, "INTERNAL_ERROR")
		return
	}
	var count int
	if err = tx.QueryRowContext(r.Context(), "SELECT count(*) FROM invite_attempts WHERE client=?", client).Scan(&count); err != nil {
		writeError(w, 500, "INTERNAL_ERROR")
		return
	}
	if count >= 10 {
		writeError(w, 429, "RATE_LIMITED")
		return
	}
	if _, err = tx.ExecContext(r.Context(), "INSERT INTO invite_attempts VALUES(?,?)", client, now.Format(time.RFC3339Nano)); err != nil {
		writeError(w, 500, "INTERNAL_ERROR")
		return
	}
	var family, expiry string
	var used sql.NullString
	err = tx.QueryRowContext(r.Context(), "SELECT family_id,expires_at,used_at FROM invites WHERE code_hash=?", hashed(body.Code)).Scan(&family, &expiry, &used)
	deadline, parseErr := time.Parse(time.RFC3339Nano, expiry)
	if err == sql.ErrNoRows || (err == nil && (used.Valid || parseErr != nil || !deadline.After(now))) {
		if tx.Commit() != nil {
			writeError(w, 500, "INTERNAL_ERROR")
			return
		}
		writeError(w, 409, "INVITE_USED")
		return
	}
	if err != nil {
		writeError(w, 500, "INTERNAL_ERROR")
		return
	}
	var existing string
	err = tx.QueryRowContext(r.Context(), "SELECT family_id FROM family_members WHERE user_id=?", u.ID).Scan(&existing)
	if err == nil {
		writeError(w, 409, "CONFLICT")
		return
	}
	if err != sql.ErrNoRows {
		writeError(w, 500, "INTERNAL_ERROR")
		return
	}
	if _, err = tx.ExecContext(r.Context(), "UPDATE invites SET used_at=? WHERE code_hash=?", now.Format(time.RFC3339Nano), hashed(body.Code)); err != nil {
		writeError(w, 500, "INTERNAL_ERROR")
		return
	}
	if _, err = tx.ExecContext(r.Context(), "INSERT INTO family_members VALUES(?,?,?)", family, u.ID, "child"); err != nil {
		writeError(w, 500, "INTERNAL_ERROR")
		return
	}
	if body.DisplayName != "" {
		if _, err = tx.ExecContext(r.Context(), "INSERT INTO child_profiles(child_id,display_name) VALUES(?,?)", u.ID, body.DisplayName); err != nil {
			writeError(w, 500, "INTERNAL_ERROR")
			return
		}
	}
	scopes, _ := json.Marshal(body.Scopes)
	if body.Scopes == nil {
		scopes = []byte("[]")
	}
	if _, err = tx.ExecContext(r.Context(), "INSERT INTO consents VALUES(?,?,?,?,?)", u.ID, family, body.Version, string(scopes), len(body.Scopes) > 0); err != nil {
		writeError(w, 500, "INTERNAL_ERROR")
		return
	}
	if err = tx.Commit(); err != nil {
		writeError(w, 500, "INTERNAL_ERROR")
		return
	}
	writeJSON(w, 200, map[string]string{"familyId": family, "membershipStatus": "active"})
}

func (s *Server) updateConsent(w http.ResponseWriter, r *http.Request) {
	u, ok := s.role(w, r, "child")
	if !ok {
		return
	}
	var body struct {
		Version string   `json:"version"`
		Scopes  []string `json:"scopes"`
		Enabled bool     `json:"enabled"`
	}
	if !decode(w, r, &body) {
		return
	}
	if body.Version == "" || len(body.Version) > 100 || !validScopes(body.Scopes) {
		writeError(w, 422, "INVALID_REQUEST")
		return
	}
	keys := r.Header.Values("Idempotency-Key")
	key := ""
	if len(keys) > 0 {
		key = keys[0]
		if len(keys) != 1 || body.Enabled || !validConsentRequestKey(key) {
			writeError(w, 422, "INVALID_REQUEST")
			return
		}
	}
	if body.Scopes == nil {
		body.Scopes = []string{}
	}
	scopes, _ := json.Marshal(body.Scopes)
	tx, err := s.db.BeginTx(r.Context(), nil)
	if err != nil {
		writeError(w, 500, "INTERNAL_ERROR")
		return
	}
	defer tx.Rollback()
	payload, _ := json.Marshal(body)
	if key != "" {
		var previous string
		err = tx.QueryRowContext(r.Context(), "SELECT payload_hash FROM consent_requests WHERE child_id=? AND request_key=?", u.ID, hashed(key)).Scan(&previous)
		if err == nil {
			if previous != hashed(string(payload)) {
				writeError(w, 409, "CONFLICT")
				return
			}
			writeJSON(w, 200, map[string]any{"activeScopes": []string{}, "duplicate": true})
			return
		}
		if err != sql.ErrNoRows {
			writeError(w, 500, "INTERNAL_ERROR")
			return
		}
	}
	result, err := tx.ExecContext(r.Context(), "UPDATE consents SET version=?, scopes=?, enabled=? WHERE child_id=?", body.Version, string(scopes), body.Enabled, u.ID)
	if err != nil {
		writeError(w, 500, "INTERNAL_ERROR")
		return
	}
	n, err := result.RowsAffected()
	if err != nil {
		writeError(w, 500, "INTERNAL_ERROR")
		return
	}
	if n == 0 {
		writeError(w, 403, "FORBIDDEN")
		return
	}
	if key != "" {
		if _, err = tx.ExecContext(r.Context(), "INSERT INTO consent_requests VALUES(?,?,?)", u.ID, hashed(key), hashed(string(payload))); err != nil {
			writeError(w, 500, "INTERNAL_ERROR")
			return
		}
	}
	if err = tx.Commit(); err != nil {
		writeError(w, 500, "INTERNAL_ERROR")
		return
	}
	if !body.Enabled {
		body.Scopes = []string{}
	}
	response := map[string]any{"activeScopes": body.Scopes}
	if key != "" {
		response["duplicate"] = false
	}
	writeJSON(w, 200, response)
}

func validConsentRequestKey(key string) bool {
	if len(key) == 0 || len(key) > 128 {
		return false
	}
	for _, c := range key {
		if !((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '-' || c == '_' || c == '.' || c == ':') {
			return false
		}
	}
	return true
}
