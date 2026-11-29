package api

import (
	"context"
	"crypto/rand"
	"crypto/sha256"
	"crypto/subtle"
	"database/sql"
	_ "embed"
	"encoding/hex"
	"encoding/json"
	"errors"
	"io"
	"net"
	"net/http"
	"strings"
	"time"
)

//go:embed schema.sql
var schema string

type user struct{ ID, Role string }

type sessionResponse struct {
	Token string `json:"token"`
	User  struct {
		ID   string `json:"id"`
		Role string `json:"role"`
	} `json:"user"`
	ExpiresAt string `json:"expiresAt"`
}

func issueSession(ctx context.Context, tx *sql.Tx, account user, expires time.Time) (sessionResponse, error) {
	var session sessionResponse
	token, err := randomToken()
	if err != nil {
		return session, err
	}
	session.Token = token
	session.User.ID = account.ID
	session.User.Role = account.Role
	session.ExpiresAt = expires.Format(time.RFC3339Nano)
	_, err = tx.ExecContext(ctx, "INSERT INTO sessions VALUES (?, ?, ?, NULL)", hashed(token), account.ID, session.ExpiresAt)
	return session, err
}

func randomToken() (string, error) {
	buf := make([]byte, 32)
	if _, err := rand.Read(buf); err != nil {
		return "", err
	}
	return hex.EncodeToString(buf), nil
}

func hashed(s string) string { sum := sha256.Sum256([]byte(s)); return hex.EncodeToString(sum[:]) }

func writeError(w http.ResponseWriter, status int, code string) {
	id := operationID()
	if o, ok := w.(*operationResponse); ok {
		o.code = code
		o.requestID = id
	}
	writeJSON(w, status, map[string]any{"error": map[string]string{"code": code, "message": code, "requestId": id}})
}

func decode(w http.ResponseWriter, r *http.Request, dst any) bool {
	if err := decodeJSON(w, r, dst); err != nil {
		decodeError(w, err)
		return false
	}
	return true
}

func decodeJSON(w http.ResponseWriter, r *http.Request, dst any) error {
	r.Body = http.MaxBytesReader(w, r.Body, 128*1024)
	d := json.NewDecoder(r.Body)
	d.DisallowUnknownFields()
	if err := d.Decode(dst); err != nil {
		return err
	}
	var extra any
	err := d.Decode(&extra)
	if err == nil {
		return errors.New("request contains multiple JSON values")
	}
	if err == io.EOF {
		return nil
	}
	return err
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
		Role             string `json:"role"`
		Code             string `json:"demo_access_code"`
		DeviceCredential string `json:"device_credential,omitempty"`
	}
	if !decode(w, r, &body) {
		return
	}
	if body.Role != "parent" && body.Role != "child" && body.Role != "admin" {
		writeError(w, 422, "INVALID_REQUEST")
		return
	}
	if body.DeviceCredential != "" {
		key, err := hex.DecodeString(body.DeviceCredential)
		if err != nil || len(key) != 32 {
			writeError(w, 422, "INVALID_REQUEST")
			return
		}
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
	userID, err := demoAccount(r.Context(), tx, body.Role, body.DeviceCredential, now)
	if errors.Is(err, errDemoAccountUnavailable) {
		writeError(w, 403, "ACCOUNT_UNAVAILABLE")
		return
	}
	if err != nil {
		writeError(w, 500, "INTERNAL_ERROR")
		return
	}
	session, err := issueSession(r.Context(), tx, user{ID: userID, Role: body.Role}, now.Add(8*time.Hour))
	if err != nil {
		writeError(w, 500, "INTERNAL_ERROR")
		return
	}
	if err = tx.Commit(); err != nil {
		writeError(w, 500, "INTERNAL_ERROR")
		return
	}
	writeJSON(w, 200, session)
}

// A test device can sign back in to the same account after an operator restores it.
var errDemoAccountUnavailable = errors.New("demo account unavailable")

func demoAccount(ctx context.Context, tx *sql.Tx, role, credential string, now time.Time) (string, error) {
	if credential != "" {
		var id, existingRole, status string
		err := tx.QueryRowContext(ctx, `SELECT u.id,u.role,COALESCE(m.status,'active')
           FROM demo_device_accounts d JOIN users u ON u.id=d.user_id
           LEFT JOIN member_state m ON m.user_id=u.id WHERE d.credential_hash=?`,
			hashed(credential)).Scan(&id, &existingRole, &status)
		if err == nil {
			if existingRole != role || status != "active" {
				return "", errDemoAccountUnavailable
			}
			return id, nil
		}
		if !errors.Is(err, sql.ErrNoRows) {
			return "", err
		}
	}
	id, err := randomToken()
	if err != nil {
		return "", err
	}
	if _, err = tx.ExecContext(ctx, "INSERT INTO users VALUES(?,?,?)", id, role, now.Format(time.RFC3339Nano)); err != nil {
		return "", err
	}
	if credential != "" {
		_, err = tx.ExecContext(ctx, "INSERT INTO demo_device_accounts(credential_hash,user_id) VALUES(?,?)", hashed(credential), id)
	}
	return id, err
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
		JOIN users u ON u.id=s.user_id LEFT JOIN member_state m ON m.user_id=u.id
        WHERE s.token_hash=? AND s.revoked_at IS NULL AND COALESCE(m.status,'active')='active'`, hashed(token)).Scan(&u.ID, &u.Role, &expires)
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
	usageConsent := false
	for _, scope := range scopes {
		if scope == "usage" {
			usageConsent = true
		}
	}
	children := []map[string]string{}
	if u.Role == "parent" && familyID != "" {
		rows, err := s.db.QueryContext(r.Context(), "SELECT m.user_id, COALESCE(p.display_name, '') FROM family_members m LEFT JOIN child_profiles p ON p.child_id=m.user_id WHERE m.family_id=? AND m.role='child' ORDER BY m.user_id", familyID)
		if err != nil {
			writeError(w, 500, "INTERNAL_ERROR")
			return
		}
		for rows.Next() {
			var id, displayName string
			if err = rows.Scan(&id, &displayName); err != nil {
				break
			}
			child := map[string]string{"id": id}
			if displayName != "" {
				child["displayName"] = displayName
			}
			children = append(children, child)
		}
		if err == nil {
			err = rows.Err()
		}
		rows.Close()
		if err != nil {
			writeError(w, 500, "INTERNAL_ERROR")
			return
		}
	}
	profile := map[string]any{"id": u.ID, "role": u.Role, "family": family, "scopes": scopes,
		"children": children, "capabilities": map[string]any{"usageCollectionConsent": usageConsent, "usageGoalEnforcement": "unsupported"}}
	if u.Role == "parent" {
		subscription, err := readSubscription(r.Context(), s.db, u.ID)
		if err != nil {
			writeError(w, 500, "INTERNAL_ERROR")
			return
		}
		profile["subscription"] = subscription
	}
	profile["serverTimeUtcMs"] = time.Now().UnixMilli()
	writeJSON(w, 200, profile)
}
