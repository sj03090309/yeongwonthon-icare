package api

import (
	"database/sql"
	"net/http"
	"regexp"
)

type appPolicy struct {
	AppKey       string `json:"appKey"`
	Mode         string `json:"mode"`
	DailyLimitMs *int64 `json:"dailyLimitMs"`
}

var appPolicyKey = regexp.MustCompile(`^[a-f0-9]{64}$`)

func (s *Server) policyTx(w http.ResponseWriter, r *http.Request, parentID, childID string) (*sql.Tx, bool) {
	tx, err := s.db.BeginTx(r.Context(), nil)
	if err != nil {
		writeError(w, 500, "INTERNAL_ERROR")
		return nil, false
	}
	if parentID != "" {
		allowed, err := parentOf(r.Context(), tx, parentID, childID)
		if err != nil {
			tx.Rollback()
			writeError(w, 500, "INTERNAL_ERROR")
			return nil, false
		}
		if !allowed {
			tx.Rollback()
			writeError(w, 403, "FORBIDDEN")
			return nil, false
		}
	}
	allowed, err := consentOK(r.Context(), tx, childID, "")
	if err != nil {
		tx.Rollback()
		writeError(w, 500, "INTERNAL_ERROR")
		return nil, false
	}
	if !allowed {
		tx.Rollback()
		writeError(w, 403, "CONSENT_REQUIRED")
		return nil, false
	}
	return tx, true
}

func (s *Server) setAppPolicy(w http.ResponseWriter, r *http.Request) {
	u, ok := s.role(w, r, "parent")
	if !ok {
		return
	}
	var body appPolicy
	if !decode(w, r, &body) {
		return
	}
	if !appPolicyKey.MatchString(body.AppKey) || (body.Mode != "allow" && body.Mode != "block" && body.Mode != "limit") || (body.Mode == "limit" && (body.DailyLimitMs == nil || *body.DailyLimitMs < 60000 || *body.DailyLimitMs > 86400000)) || (body.Mode != "limit" && body.DailyLimitMs != nil) {
		writeError(w, 422, "INVALID_REQUEST")
		return
	}
	child := r.PathValue("childID")
	tx, ok := s.policyTx(w, r, u.ID, child)
	if !ok {
		return
	}
	defer tx.Rollback()
	_, err := tx.ExecContext(r.Context(), `INSERT INTO app_policies(child_id,app_key,mode,daily_limit_ms) VALUES(?,?,?,?) ON CONFLICT(child_id,app_key) DO UPDATE SET mode=excluded.mode,daily_limit_ms=excluded.daily_limit_ms`, child, body.AppKey, body.Mode, body.DailyLimitMs)
	if err != nil {
		writeError(w, 500, "INTERNAL_ERROR")
		return
	}
	if err = tx.Commit(); err != nil {
		writeError(w, 500, "INTERNAL_ERROR")
		return
	}
	writeJSON(w, 200, body)
}

func (s *Server) getParentAppPolicies(w http.ResponseWriter, r *http.Request) {
	u, ok := s.role(w, r, "parent")
	if !ok {
		return
	}
	s.readAppPolicies(w, r, u.ID, r.PathValue("childID"))
}

func (s *Server) getChildAppPolicies(w http.ResponseWriter, r *http.Request) {
	u, ok := s.role(w, r, "child")
	if !ok {
		return
	}
	s.readAppPolicies(w, r, "", u.ID)
}

func (s *Server) readAppPolicies(w http.ResponseWriter, r *http.Request, parent, child string) {
	tx, ok := s.policyTx(w, r, parent, child)
	if !ok {
		return
	}
	defer tx.Rollback()
	rows, err := tx.QueryContext(r.Context(), "SELECT app_key,mode,daily_limit_ms FROM app_policies WHERE child_id=? ORDER BY app_key", child)
	if err != nil {
		writeError(w, 500, "INTERNAL_ERROR")
		return
	}
	policies := []appPolicy{}
	for rows.Next() {
		var p appPolicy
		if err = rows.Scan(&p.AppKey, &p.Mode, &p.DailyLimitMs); err != nil {
			break
		}
		policies = append(policies, p)
	}
	if err == nil {
		err = rows.Err()
	}
	rows.Close()
	if err != nil {
		writeError(w, 500, "INTERNAL_ERROR")
		return
	}
	writeJSON(w, 200, map[string]any{"policies": policies})
}
