package api

import (
	"context"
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

type familyJoinInput struct {
	Code        string   `json:"code"`
	Version     string   `json:"consentVersion"`
	Scopes      []string `json:"scopes"`
	DisplayName string   `json:"displayName"`
}

func (body *familyJoinInput) valid() bool {
	body.DisplayName = strings.TrimSpace(body.DisplayName)
	return body.Code != "" && len(body.Code) <= 200 &&
		body.Version != "" && len(body.Version) <= 100 && validScopes(body.Scopes) &&
		utf8.RuneCountInString(body.DisplayName) <= 30 &&
		strings.IndexFunc(body.DisplayName, unicode.IsControl) == -1
}

func (s *Server) joinFamily(w http.ResponseWriter, r *http.Request) {
	u, ok := s.role(w, r, "child")
	if !ok {
		return
	}
	var body familyJoinInput
	if !decode(w, r, &body) {
		return
	}
	if !body.valid() {
		writeError(w, 422, "INVALID_REQUEST")
		return
	}
	now := time.Now().UTC()
	ctx := r.Context()
	tx, err := s.db.BeginTx(ctx, nil)
	if err != nil {
		writeError(w, 500, "INTERNAL_ERROR")
		return
	}
	defer tx.Rollback()
	codeHash := hashed(body.Code)
	family, ok := claimFamilyInvite(w, r, tx, codeHash, now)
	if !ok {
		return
	}
	var existing string
	err = tx.QueryRowContext(ctx, "SELECT family_id FROM family_members WHERE user_id=?", u.ID).Scan(&existing)
	if err == nil {
		writeError(w, 409, "CONFLICT")
		return
	}
	if err != sql.ErrNoRows ||
		recordFamilyJoin(ctx, tx, family, u.ID, codeHash, body, now) != nil ||
		tx.Commit() != nil {
		writeError(w, 500, "INTERNAL_ERROR")
		return
	}
	writeJSON(w, 200, map[string]string{"familyId": family, "membershipStatus": "active"})
}

func claimFamilyInvite(w http.ResponseWriter, r *http.Request, tx *sql.Tx, codeHash string, now time.Time) (string, bool) {
	client, _, err := net.SplitHostPort(r.RemoteAddr)
	if err != nil {
		client = r.RemoteAddr
	}
	ctx := r.Context()
	if _, err = tx.ExecContext(ctx, "DELETE FROM invite_attempts WHERE attempted_at < ?", now.Add(-10*time.Minute).Format(time.RFC3339Nano)); err != nil {
		writeError(w, 500, "INTERNAL_ERROR")
		return "", false
	}
	var count int
	if err = tx.QueryRowContext(ctx, "SELECT count(*) FROM invite_attempts WHERE client=?", client).Scan(&count); err != nil {
		writeError(w, 500, "INTERNAL_ERROR")
		return "", false
	}
	if count >= 10 {
		writeError(w, 429, "RATE_LIMITED")
		return "", false
	}
	if _, err = tx.ExecContext(ctx, "INSERT INTO invite_attempts VALUES(?,?)", client, now.Format(time.RFC3339Nano)); err != nil {
		writeError(w, 500, "INTERNAL_ERROR")
		return "", false
	}
	var family, expiry string
	var used sql.NullString
	err = tx.QueryRowContext(ctx, "SELECT family_id,expires_at,used_at FROM invites WHERE code_hash=?", codeHash).Scan(&family, &expiry, &used)
	deadline, parseErr := time.Parse(time.RFC3339Nano, expiry)
	if err == sql.ErrNoRows || (err == nil && (used.Valid || parseErr != nil || !deadline.After(now))) {
		if tx.Commit() != nil {
			writeError(w, 500, "INTERNAL_ERROR")
			return "", false
		}
		writeError(w, 409, "INVITE_USED")
		return "", false
	}
	if err != nil {
		writeError(w, 500, "INTERNAL_ERROR")
		return "", false
	}
	return family, true
}

func recordFamilyJoin(ctx context.Context, tx *sql.Tx, family, child, codeHash string, body familyJoinInput, now time.Time) error {
	if _, err := tx.ExecContext(ctx, "UPDATE invites SET used_at=? WHERE code_hash=?", now.Format(time.RFC3339Nano), codeHash); err != nil {
		return err
	}
	if _, err := tx.ExecContext(ctx, "INSERT INTO family_members VALUES(?,?,?)", family, child, "child"); err != nil {
		return err
	}
	if body.DisplayName != "" {
		if _, err := tx.ExecContext(ctx, "INSERT INTO child_profiles(child_id,display_name) VALUES(?,?)", child, body.DisplayName); err != nil {
			return err
		}
	}
	scopes, _ := json.Marshal(body.Scopes)
	if body.Scopes == nil {
		scopes = []byte("[]")
	}
	_, err := tx.ExecContext(ctx, "INSERT INTO consents VALUES(?,?,?,?,?)", child, family, body.Version, string(scopes), len(body.Scopes) > 0)
	return err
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
