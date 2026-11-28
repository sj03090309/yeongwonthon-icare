package api

import (
	"context"
	"database/sql"
	"encoding/json"
	"net/http"
	"strings"
	"time"
	_ "time/tzdata"
)

type usageRow struct {
	ID              string           `json:"id"`
	LocalDate       string           `json:"localDate"`
	AppKey          string           `json:"appKey,omitempty"`
	Category        string           `json:"category"`
	DurationMs      *int64           `json:"durationMs"`
	SessionCount    *int64           `json:"sessionCount"`
	NightDurationMs *int64           `json:"nightDurationMs"`
	TimeBands       map[string]int64 `json:"timeBands,omitempty"`
	Quality         string           `json:"quality"`
}

type activityBatch struct {
	BatchID        string `json:"batchId"`
	DeviceID       string `json:"deviceId"`
	Source         string `json:"source"`
	ConsentVersion string `json:"consentVersion"`
	Period         struct {
		From     string `json:"from"`
		To       string `json:"to"`
		TimeZone string `json:"timeZone"`
	} `json:"period"`
	Usage []usageRow `json:"usage"`
}

func validSource(source string) bool { return source == "live" || source == "synthetic" }

func validateBatch(b activityBatch) bool {
	if b.BatchID == "" || len(b.BatchID) > 128 || b.DeviceID == "" || len(b.DeviceID) > 128 || b.ConsentVersion == "" || len(b.ConsentVersion) > 100 || !validSource(b.Source) || len(b.Usage) > 500 || b.Usage == nil {
		return false
	}
	start, err := time.Parse(time.RFC3339, b.Period.From)
	if err != nil {
		return false
	}
	end, err := time.Parse(time.RFC3339, b.Period.To)
	if err != nil || !start.Before(end) || end.Sub(start) > 7*24*time.Hour || end.After(time.Now()) {
		return false
	}
	zone, err := time.LoadLocation(b.Period.TimeZone)
	if err != nil {
		return false
	}
	first, last := start.In(zone).Format("2006-01-02"), end.In(zone).Format("2006-01-02")
	ids := map[string]bool{}
	keys := map[string]bool{}
	for _, row := range b.Usage {
		_, err := time.Parse("2006-01-02", row.LocalDate)
		if err != nil || row.LocalDate < first || row.LocalDate > last || row.ID == "" || len(row.ID) > 128 || len(row.AppKey) > 200 || row.Category == "" || len(row.Category) > 100 || row.Quality == "" || len(row.Quality) > 100 || row.DurationMs == nil || *row.DurationMs < 0 || *row.DurationMs > 86400000 || (row.SessionCount != nil && *row.SessionCount < 0) || (row.NightDurationMs != nil && (*row.NightDurationMs < 0 || *row.NightDurationMs > *row.DurationMs)) {
			return false
		}
		var total int64
		for _, v := range row.TimeBands {
			if v < 0 || v > 86400000 || total > 86400000-v {
				return false
			}
			total += v
		}
		if row.TimeBands != nil && total != *row.DurationMs {
			return false
		}
		key := row.LocalDate + "\x00" + rowKey(row)
		if ids[row.ID] || keys[key] {
			return false
		}
		ids[row.ID] = true
		keys[key] = true
	}
	return true
}

func rowKey(row usageRow) string {
	if row.AppKey != "" {
		return "app:" + row.AppKey
	}
	return "category:" + row.Category
}

func consentOK(ctx context.Context, tx *sql.Tx, child, version string) (bool, error) {
	var scopes, storedVersion string
	var enabled bool
	err := tx.QueryRowContext(ctx, "SELECT scopes,version,enabled FROM consents WHERE child_id=?", child).Scan(&scopes, &storedVersion, &enabled)
	if err == sql.ErrNoRows {
		return false, nil
	}
	if err != nil {
		return false, err
	}
	var list []string
	if err = json.Unmarshal([]byte(scopes), &list); err != nil {
		return false, err
	}
	if !enabled || (version != "" && version != storedVersion) {
		return false, nil
	}
	for _, scope := range list {
		if scope == "usage" {
			return true, nil
		}
	}
	return false, nil
}

func parentOf(ctx context.Context, tx *sql.Tx, parent, child string) (bool, error) {
	var v int
	err := tx.QueryRowContext(ctx, `SELECT 1 FROM family_members p JOIN family_members c ON p.family_id=c.family_id WHERE p.user_id=? AND p.role='parent' AND c.user_id=? AND c.role='child'`, parent, child).Scan(&v)
	if err == sql.ErrNoRows {
		return false, nil
	}
	return err == nil, err
}

func (s *Server) uploadActivity(w http.ResponseWriter, r *http.Request) {
	obs := &uploadObservation{ResponseWriter: w, source: "unknown"}
	defer s.finishUpload(obs)
	w = obs
	u, ok := s.role(w, r, "child")
	if !ok {
		return
	}
	var body activityBatch
	if !decode(w, r, &body) {
		return
	}
	if validSource(body.Source) {
		obs.source = body.Source
	}
	if !validateBatch(body) {
		writeError(w, 422, "INVALID_REQUEST")
		return
	}
	bytes, err := json.Marshal(body)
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
	allowed, err := consentOK(r.Context(), tx, u.ID, body.ConsentVersion)
	if err != nil {
		writeError(w, 500, "INTERNAL_ERROR")
		return
	}
	if !allowed {
		writeError(w, 403, "CONSENT_REQUIRED")
		return
	}
	var old string
	err = tx.QueryRowContext(r.Context(), "SELECT payload_hash FROM activity_batches WHERE child_id=? AND batch_id=?", u.ID, body.BatchID).Scan(&old)
	if err == nil {
		if old != hashed(string(bytes)) {
			writeError(w, 409, "CONFLICT")
			return
		}
		writeJSON(w, 200, map[string]any{"accepted": true, "duplicate": true, "reportStatus": "pending", "batchId": body.BatchID})
		return
	}
	if err != sql.ErrNoRows {
		writeError(w, 500, "INTERNAL_ERROR")
		return
	}
	if _, err = tx.ExecContext(r.Context(), "INSERT INTO activity_batches VALUES(?,?,?,?)", u.ID, body.BatchID, hashed(string(bytes)), time.Now().UTC().Format(time.RFC3339Nano)); err != nil {
		writeError(w, 500, "INTERNAL_ERROR")
		return
	}
	if _, err = tx.ExecContext(r.Context(), "UPDATE reports SET stale=1 WHERE child_id=? AND source=?", u.ID, body.Source); err != nil {
		writeError(w, 500, "INTERNAL_ERROR")
		return
	}
	jobID, err := randomToken()
	if err != nil {
		writeError(w, 500, "INTERNAL_ERROR")
		return
	}
	end, _ := time.Parse(time.RFC3339, body.Period.To)
	zone, _ := time.LoadLocation(body.Period.TimeZone)
	endDate := end.In(zone).Format("2006-01-02")
	if _, err = tx.ExecContext(r.Context(), `INSERT INTO report_jobs VALUES(?,?,?,?,?) ON CONFLICT(child_id,source) DO UPDATE SET job_id=excluded.job_id,period_end=excluded.period_end,status=excluded.status`, u.ID, body.Source, jobID, endDate, "pending"); err != nil {
		writeError(w, 500, "INTERNAL_ERROR")
		return
	}
	for _, row := range body.Usage {
		data, err := json.Marshal(row)
		if err != nil {
			writeError(w, 500, "INTERNAL_ERROR")
			return
		}
		_, err = tx.ExecContext(r.Context(), `INSERT INTO usage_daily VALUES(?,?,?,?,?) ON CONFLICT(child_id,source,local_date,app_key) DO UPDATE SET data=excluded.data`, u.ID, body.Source, row.LocalDate, rowKey(row), string(data))
		if err != nil {
			writeError(w, 500, "INTERNAL_ERROR")
			return
		}
	}
	if err = tx.Commit(); err != nil {
		writeError(w, 500, "INTERNAL_ERROR")
		return
	}
	s.scheduleReport(u.ID, body.Source, jobID, endDate)
	writeJSON(w, 200, map[string]any{"accepted": true, "duplicate": false, "reportStatus": "pending", "batchId": body.BatchID})
}

func (s *Server) getUsage(w http.ResponseWriter, r *http.Request) {
	u, ok := s.role(w, r, "parent")
	if !ok {
		return
	}
	from, to, source := r.URL.Query().Get("from"), r.URL.Query().Get("to"), r.URL.Query().Get("source")
	if source == "" {
		source = "live"
	}
	_, e1 := time.Parse("2006-01-02", from)
	_, e2 := time.Parse("2006-01-02", to)
	if e1 != nil || e2 != nil || from > to || !validSource(source) {
		writeError(w, 422, "INVALID_RANGE")
		return
	}
	tx, err := s.db.BeginTx(r.Context(), nil)
	if err != nil {
		writeError(w, 500, "INTERNAL_ERROR")
		return
	}
	defer tx.Rollback()
	child := r.PathValue("childID")
	allowed, err := parentOf(r.Context(), tx, u.ID, child)
	if err != nil {
		writeError(w, 500, "INTERNAL_ERROR")
		return
	}
	if !allowed {
		writeError(w, 403, "FORBIDDEN")
		return
	}
	allowed, err = consentOK(r.Context(), tx, child, "")
	if err != nil {
		writeError(w, 500, "INTERNAL_ERROR")
		return
	}
	if !allowed {
		writeError(w, 403, "CONSENT_REQUIRED")
		return
	}
	rows, err := tx.QueryContext(r.Context(), "SELECT data FROM usage_daily WHERE child_id=? AND source=? AND local_date BETWEEN ? AND ? ORDER BY local_date,app_key", child, source, from, to)
	if err != nil {
		writeError(w, 500, "INTERNAL_ERROR")
		return
	}
	data := []json.RawMessage{}
	for rows.Next() {
		var value string
		if err = rows.Scan(&value); err != nil {
			break
		}
		data = append(data, json.RawMessage(value))
	}
	if err == nil {
		err = rows.Err()
	}
	rows.Close()
	if err != nil {
		writeError(w, 500, "INTERNAL_ERROR")
		return
	}
	writeJSON(w, 200, map[string]any{"source": source, "usage": data})
}

func (s *Server) setUsageGoal(w http.ResponseWriter, r *http.Request) {
	u, ok := s.role(w, r, "parent")
	if !ok {
		return
	}
	var body struct {
		AppKey       string `json:"appKey"`
		DailyLimitMs *int64 `json:"dailyLimitMs"`
	}
	if !decode(w, r, &body) {
		return
	}
	if len(body.AppKey) > 200 || body.DailyLimitMs == nil || *body.DailyLimitMs < 0 || *body.DailyLimitMs > 86400000 {
		writeError(w, 422, "INVALID_REQUEST")
		return
	}
	tx, err := s.db.BeginTx(r.Context(), nil)
	if err != nil {
		writeError(w, 500, "INTERNAL_ERROR")
		return
	}
	defer tx.Rollback()
	child := r.PathValue("childID")
	allowed, err := parentOf(r.Context(), tx, u.ID, child)
	if err != nil {
		writeError(w, 500, "INTERNAL_ERROR")
		return
	}
	if !allowed {
		writeError(w, 403, "FORBIDDEN")
		return
	}
	allowed, err = consentOK(r.Context(), tx, child, "")
	if err != nil {
		writeError(w, 500, "INTERNAL_ERROR")
		return
	}
	if !allowed {
		writeError(w, 403, "CONSENT_REQUIRED")
		return
	}
	_, err = tx.ExecContext(r.Context(), `INSERT INTO usage_goals VALUES(?,?,?) ON CONFLICT(child_id,app_key) DO UPDATE SET daily_limit_ms=excluded.daily_limit_ms`, child, body.AppKey, *body.DailyLimitMs)
	if err != nil || tx.Commit() != nil {
		writeError(w, 500, "INTERNAL_ERROR")
		return
	}
	var key any
	if strings.TrimSpace(body.AppKey) != "" {
		key = body.AppKey
	}
	writeJSON(w, 200, map[string]any{"appKey": key, "dailyLimitMs": *body.DailyLimitMs, "enforced": false})
}

func (s *Server) deleteActivity(w http.ResponseWriter, r *http.Request) {
	u, ok := s.role(w, r, "child")
	if !ok {
		return
	}
	tx, err := s.db.BeginTx(r.Context(), nil)
	if err != nil {
		writeError(w, 500, "INTERNAL_ERROR")
		return
	}
	defer tx.Rollback()
	for _, q := range []string{"UPDATE consents SET enabled=0 WHERE child_id=?", "DELETE FROM usage_daily WHERE child_id=?", "DELETE FROM activity_batches WHERE child_id=?", "DELETE FROM usage_goals WHERE child_id=?", "DELETE FROM reports WHERE child_id=?", "DELETE FROM report_jobs WHERE child_id=?"} {
		if _, err = tx.ExecContext(r.Context(), q, u.ID); err != nil {
			writeError(w, 500, "INTERNAL_ERROR")
			return
		}
	}
	if err = tx.Commit(); err != nil {
		writeError(w, 500, "INTERNAL_ERROR")
		return
	}
	writeJSON(w, 200, map[string]any{"deleted": true, "collectionEnabled": false})
}
