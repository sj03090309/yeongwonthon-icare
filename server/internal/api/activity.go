package api

import (
	"context"
	"database/sql"
	"encoding/json"
	"net/http"
	"strings"
	"time"
	_ "time/tzdata"
	"unicode"
	"unicode/utf8"
)

type usageRow struct {
	ID              string           `json:"id"`
	LocalDate       string           `json:"localDate"`
	AppKey          string           `json:"appKey,omitempty"`
	AppName         string           `json:"appName,omitempty"`
	Category        string           `json:"category"`
	CategorySource  string           `json:"categorySource,omitempty"`
	DurationMs      *int64           `json:"durationMs"`
	SessionCount    *int64           `json:"sessionCount"`
	NightDurationMs *int64           `json:"nightDurationMs"`
	TimeBands       map[string]int64 `json:"timeBands,omitempty"`
	Quality         string           `json:"quality"`
	Comparison      *comparisonUsage `json:"comparison,omitempty"`
	fullDay         bool
	timeZone        string
}

type comparisonUsage struct {
	Until           string           `json:"until"`
	DurationMs      *int64           `json:"durationMs"`
	NightDurationMs *int64           `json:"nightDurationMs"`
	TimeBands       map[string]int64 `json:"timeBands"`
}

type storedUsage struct {
	usageRow
	FullDay       bool   `json:"fullDay"`
	ObservedUntil int64  `json:"observedUntil"`
	TimeZone      string `json:"timeZone,omitempty"`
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
	first, last := start.In(zone).Format("2006-01-02"), end.Add(-time.Nanosecond).In(zone).Format("2006-01-02")
	ids := map[string]bool{}
	keys := map[string]bool{}
	for _, row := range b.Usage {
		if row.CategorySource != "" && row.CategorySource != "android_os" && row.CategorySource != "unavailable" {
			return false
		}
		if row.AppName != "" && (row.AppKey == "" || row.AppName != strings.TrimSpace(row.AppName) || utf8.RuneCountInString(row.AppName) > 100 || strings.IndexFunc(row.AppName, unicode.IsControl) >= 0) {
			return false
		}
		_, err := time.Parse("2006-01-02", row.LocalDate)
		if err != nil || row.LocalDate < first || row.LocalDate > last || row.ID == "" || len(row.ID) > 128 || len(row.AppKey) > 200 || row.Category == "" || len(row.Category) > 100 || row.Quality == "" || len(row.Quality) > 100 || row.DurationMs == nil || *row.DurationMs < 0 || *row.DurationMs > 86400000 || (row.SessionCount != nil && *row.SessionCount < 0) || (row.NightDurationMs != nil && (*row.NightDurationMs < 0 || *row.NightDurationMs > *row.DurationMs)) {
			return false
		}
		dayStart, err := time.ParseInLocation("2006-01-02", row.LocalDate, zone)
		if err != nil {
			return false
		}
		dayEnd := dayStart.AddDate(0, 0, 1)
		observedStart, observedEnd := start, end
		if observedStart.Before(dayStart) {
			observedStart = dayStart
		}
		if observedEnd.After(dayEnd) {
			observedEnd = dayEnd
		}
		if !observedStart.Before(observedEnd) || *row.DurationMs > observedEnd.Sub(observedStart).Milliseconds() {
			return false
		}
		var total int64
		for band, v := range row.TimeBands {
			if band != "morning" && band != "afternoon" && band != "evening" && band != "night" {
				return false
			}
			if v < 0 || v > 86400000 || total > 86400000-v {
				return false
			}
			total += v
		}
		if row.TimeBands != nil && total != *row.DurationMs {
			return false
		}
		if c := row.Comparison; c != nil {
			cutoff, parseErr := time.ParseInLocation("2006-01-02 15:04", row.LocalDate+" "+c.Until, zone)
			if parseErr != nil || cutoff.Format("2006-01-02 15:04") != row.LocalDate+" "+c.Until || !cutoff.After(dayStart) || start.After(dayStart) || cutoff.After(end) || c.DurationMs == nil || c.NightDurationMs == nil || c.TimeBands == nil || *c.DurationMs < 0 || *c.DurationMs > *row.DurationMs || *c.DurationMs > cutoff.Sub(dayStart).Milliseconds() || *c.NightDurationMs < 0 || *c.NightDurationMs > *c.DurationMs || row.NightDurationMs == nil || *c.NightDurationMs > *row.NightDurationMs || row.TimeBands == nil {
				return false
			}
			var comparisonTotal int64
			for band, value := range c.TimeBands {
				if band != "morning" && band != "afternoon" && band != "evening" && band != "night" {
					return false
				}
				if value < 0 || value > row.TimeBands[band] || comparisonTotal > 86400000-value {
					return false
				}
				comparisonTotal += value
			}
			if comparisonTotal != *c.DurationMs {
				return false
			}
			if *row.DurationMs-*c.DurationMs > observedEnd.Sub(cutoff).Milliseconds() {
				return false
			}
			if *row.NightDurationMs-*c.NightDurationMs > *row.DurationMs-*c.DurationMs {
				return false
			}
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
	err := tx.QueryRowContext(ctx, `SELECT 1 FROM family_members p JOIN family_members c ON p.family_id=c.family_id LEFT JOIN member_state m ON m.user_id=p.user_id WHERE p.user_id=? AND p.role='parent' AND c.user_id=? AND c.role='child' AND COALESCE(m.status,'active')='active'`, parent, child).Scan(&v)
	if err == sql.ErrNoRows {
		return false, nil
	}
	return err == nil, err
}

func (s *Server) uploadActivity(w http.ResponseWriter, r *http.Request) {
	obs := &operationResponse{ResponseWriter: w}
	source := "unknown"
	defer func() {
		if obs.status >= http.StatusBadRequest {
			s.recordOperation("upload", source, "error", obs.code, obs.requestID)
		} else if obs.status >= http.StatusOK && obs.status < http.StatusMultipleChoices {
			s.recordOperation("upload", source, "ok", "", "")
		}
	}()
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
		source = body.Source
	}
	if end, err := time.Parse(time.RFC3339, body.Period.To); err == nil && end.After(time.Now()) {
		writeError(w, 422, "FUTURE_PERIOD")
		return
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
		status, statusErr := currentReportStatus(r.Context(), tx, u.ID, body.Source)
		if statusErr != nil {
			writeError(w, 500, "INTERNAL_ERROR")
			return
		}
		writeJSON(w, 200, map[string]any{"accepted": true, "duplicate": true, "reportStatus": status, "batchId": body.BatchID})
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
	start, _ := time.Parse(time.RFC3339, body.Period.From)
	end, _ := time.Parse(time.RFC3339, body.Period.To)
	zone, _ := time.LoadLocation(body.Period.TimeZone)
	endDate := end.Add(-time.Nanosecond).In(zone).Format("2006-01-02")
	changed := false
	ignoredOlder, applied := false, false
	for _, row := range body.Usage {
		var conflict int
		err := tx.QueryRowContext(r.Context(), `SELECT 1 FROM usage_daily WHERE child_id=? AND source=? AND json_extract(data,'$.id')=? AND (local_date<>? OR app_key<>?) LIMIT 1`, u.ID, body.Source, row.ID, row.LocalDate, rowKey(row)).Scan(&conflict)
		if err == nil {
			writeError(w, 409, "CONFLICT")
			return
		}
		if err != sql.ErrNoRows {
			writeError(w, 500, "INTERNAL_ERROR")
			return
		}
		dayStart, _ := time.ParseInLocation("2006-01-02", row.LocalDate, zone)
		fullDay := !start.After(dayStart) && !end.Before(dayStart.AddDate(0, 0, 1))
		var previousData string
		err = tx.QueryRowContext(r.Context(), "SELECT data FROM usage_daily WHERE child_id=? AND source=? AND local_date=? AND app_key=?", u.ID, body.Source, row.LocalDate, rowKey(row)).Scan(&previousData)
		if err != nil && err != sql.ErrNoRows {
			writeError(w, 500, "INTERNAL_ERROR")
			return
		}
		var previous storedUsage
		if err == nil {
			if json.Unmarshal([]byte(previousData), &previous) != nil {
				writeError(w, 500, "INTERNAL_ERROR")
				return
			}
			if end.UnixNano() < previous.ObservedUntil || (previous.FullDay && previous.Quality == "complete" && (!fullDay || row.Quality != "complete")) {
				ignoredOlder = true
				continue
			}
		}
		timeZone := body.Period.TimeZone
		newContent, _ := json.Marshal(storedUsage{usageRow: row, FullDay: fullDay, TimeZone: timeZone})
		oldContent, _ := json.Marshal(storedUsage{usageRow: previous.usageRow, FullDay: previous.FullDay, TimeZone: previous.TimeZone})
		changed = changed || err == sql.ErrNoRows || string(newContent) != string(oldContent)
		data, err := json.Marshal(storedUsage{usageRow: row, FullDay: fullDay, ObservedUntil: end.UnixNano(), TimeZone: timeZone})
		if err != nil {
			writeError(w, 500, "INTERNAL_ERROR")
			return
		}
		_, err = tx.ExecContext(r.Context(), `INSERT INTO usage_daily VALUES(?,?,?,?,?) ON CONFLICT(child_id,source,local_date,app_key) DO UPDATE SET data=excluded.data WHERE usage_daily.data != excluded.data`, u.ID, body.Source, row.LocalDate, rowKey(row), string(data))
		if err != nil {
			writeError(w, 500, "INTERNAL_ERROR")
			return
		}
		applied = true
	}
	if ignoredOlder && !applied {
		status, err := currentReportStatus(r.Context(), tx, u.ID, body.Source)
		if err != nil || tx.Commit() != nil {
			writeError(w, 500, "INTERNAL_ERROR")
			return
		}
		writeJSON(w, 200, map[string]any{"accepted": true, "duplicate": false, "reportStatus": status, "batchId": body.BatchID})
		return
	}
	// A delayed batch can add historical data without moving the latest
	// automatic report backwards, including while a newer job is pending.
	var existingEnd string
	if err = tx.QueryRowContext(r.Context(), "SELECT COALESCE(MAX(local_date), '') FROM usage_daily WHERE child_id=? AND source=?", u.ID, body.Source).Scan(&existingEnd); err != nil {
		writeError(w, 500, "INTERNAL_ERROR")
		return
	}
	if existingEnd > endDate {
		endDate = existingEnd
	}
	err = tx.QueryRowContext(r.Context(), "SELECT period_end FROM report_jobs WHERE child_id=? AND source=?", u.ID, body.Source).Scan(&existingEnd)
	if err != nil && err != sql.ErrNoRows {
		writeError(w, 500, "INTERNAL_ERROR")
		return
	}
	if existingEnd > endDate {
		endDate = existingEnd
	}
	var existingReport string
	err = tx.QueryRowContext(r.Context(), "SELECT report_json FROM reports WHERE child_id=? AND source=?", u.ID, body.Source).Scan(&existingReport)
	if err != nil && err != sql.ErrNoRows {
		writeError(w, 500, "INTERNAL_ERROR")
		return
	}
	if err == nil {
		var previous report
		if json.Unmarshal([]byte(existingReport), &previous) != nil {
			writeError(w, 500, "INTERNAL_ERROR")
			return
		}
		if previous.Period["to"] > endDate {
			endDate = previous.Period["to"]
		}
	}
	if !changed {
		var pendingEnd, pendingStatus string
		err = tx.QueryRowContext(r.Context(), "SELECT period_end,status FROM report_jobs WHERE child_id=? AND source=?", u.ID, body.Source).Scan(&pendingEnd, &pendingStatus)
		if err != nil && err != sql.ErrNoRows {
			writeError(w, 500, "INTERNAL_ERROR")
			return
		}
		if err == nil && pendingEnd == endDate && pendingStatus == "pending" {
			if err = tx.Commit(); err != nil {
				writeError(w, 500, "INTERNAL_ERROR")
				return
			}
			writeJSON(w, 200, map[string]any{"accepted": true, "duplicate": false, "reportStatus": "pending", "batchId": body.BatchID})
			return
		}
		var reportJSON string
		var stale bool
		err = tx.QueryRowContext(r.Context(), "SELECT report_json,stale FROM reports WHERE child_id=? AND source=?", u.ID, body.Source).Scan(&reportJSON, &stale)
		if err != nil && err != sql.ErrNoRows {
			writeError(w, 500, "INTERNAL_ERROR")
			return
		}
		if err == nil && !stale {
			var previous report
			reportEnd, _ := time.Parse("2006-01-02", endDate)
			if json.Unmarshal([]byte(reportJSON), &previous) == nil && previous.ModelStatus != "error" && previous.ModelStatus != "rate_limited" && previous.Period["to"] == endDate && previous.Period["from"] == reportEnd.AddDate(0, 0, -6).Format("2006-01-02") {
				if err = tx.Commit(); err != nil {
					writeError(w, 500, "INTERNAL_ERROR")
					return
				}
				writeJSON(w, 200, map[string]any{"accepted": true, "duplicate": false, "reportStatus": previous.Status, "batchId": body.BatchID})
				return
			}
		}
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
	if _, err = tx.ExecContext(r.Context(), `INSERT INTO report_jobs VALUES(?,?,?,?,?) ON CONFLICT(child_id,source) DO UPDATE SET job_id=excluded.job_id,period_end=excluded.period_end,status=excluded.status`, u.ID, body.Source, jobID, endDate, "pending"); err != nil {
		writeError(w, 500, "INTERNAL_ERROR")
		return
	}
	if err = tx.Commit(); err != nil {
		writeError(w, 500, "INTERNAL_ERROR")
		return
	}
	s.scheduleReport(u.ID, body.Source, jobID, endDate)
	writeJSON(w, 200, map[string]any{"accepted": true, "duplicate": false, "reportStatus": "pending", "batchId": body.BatchID})
}

func currentReportStatus(ctx context.Context, tx *sql.Tx, child, source string) (string, error) {
	var status string
	err := tx.QueryRowContext(ctx, "SELECT status FROM report_jobs WHERE child_id=? AND source=?", child, source).Scan(&status)
	if err == nil {
		return status, nil
	}
	if err != sql.ErrNoRows {
		return "", err
	}
	var data string
	err = tx.QueryRowContext(ctx, "SELECT report_json FROM reports WHERE child_id=? AND source=?", child, source).Scan(&data)
	if err == sql.ErrNoRows {
		return "empty", nil
	}
	if err != nil {
		return "", err
	}
	var result report
	if err = json.Unmarshal([]byte(data), &result); err != nil {
		return "", err
	}
	if result.ModelStatus == "error" {
		return "error", nil
	}
	return result.Status, nil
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
	data := []usageRow{}
	for rows.Next() {
		var value string
		if err = rows.Scan(&value); err != nil {
			break
		}
		var row usageRow
		if err = json.Unmarshal([]byte(value), &row); err != nil {
			break
		}
		data = append(data, row)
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

func (s *Server) getUsageGoals(w http.ResponseWriter, r *http.Request) {
	u, ok := s.role(w, r, "parent")
	if !ok {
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
	rows, err := tx.QueryContext(r.Context(), "SELECT app_key,daily_limit_ms FROM usage_goals WHERE child_id=? ORDER BY app_key", child)
	if err != nil {
		writeError(w, 500, "INTERNAL_ERROR")
		return
	}
	goals := []map[string]any{}
	for rows.Next() {
		var key string
		var limit int64
		if err = rows.Scan(&key, &limit); err != nil {
			break
		}
		var appKey any
		if key != "" {
			appKey = key
		}
		goals = append(goals, map[string]any{"appKey": appKey, "dailyLimitMs": limit, "enforced": false})
	}
	if err == nil {
		err = rows.Err()
	}
	rows.Close()
	if err != nil {
		writeError(w, 500, "INTERNAL_ERROR")
		return
	}
	writeJSON(w, 200, map[string]any{"goals": goals})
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
	if len(body.AppKey) > 200 || (body.AppKey != "" && strings.TrimSpace(body.AppKey) != body.AppKey) || body.DailyLimitMs == nil || *body.DailyLimitMs < 0 || *body.DailyLimitMs > 86400000 {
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
	for _, q := range []string{"UPDATE consents SET enabled=0 WHERE child_id=?", "DELETE FROM usage_daily WHERE child_id=?", "DELETE FROM activity_batches WHERE child_id=?", "DELETE FROM usage_goals WHERE child_id=?", "DELETE FROM app_policies WHERE child_id=?", "DELETE FROM reports WHERE child_id=?", "DELETE FROM report_jobs WHERE child_id=?"} {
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
