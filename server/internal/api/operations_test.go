package api

import (
	"encoding/json"
	"net/http"
	"testing"
)

func TestManualReportFailureHasSameRequestIDInOperations(t *testing.T) {
	s, err := New(Config{DatabasePath: t.TempDir() + "/db.sqlite3", DemoCode: "secret"})
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { s.Close() })
	parent, childID, child := testFamily(t, s)
	batch := sampleBatch("ops-request-id", 1000)
	day := batch["usage"].([]map[string]any)[0]["localDate"].(string)
	if w := postJSON(t, s, "/v1/activity/batches", child, batch); w.Code != http.StatusOK {
		t.Fatal(w.Body)
	}
	s.jobs.Wait()
	// Simulate a persistence fault after a healthy upload and report.
	if _, err := s.db.Exec("UPDATE usage_daily SET data='42' WHERE child_id=?", childID); err != nil {
		t.Fatal(err)
	}
	path := "/v1/children/" + childID + "/reports"
	w := postJSON(t, s, path, parent, map[string]any{
		"source": "synthetic", "period": map[string]string{"from": day, "to": day},
	})
	if w.Code != http.StatusInternalServerError {
		t.Fatalf("report response: %d %s", w.Code, w.Body)
	}
	var response struct {
		Error struct {
			Code      string `json:"code"`
			RequestID string `json:"requestId"`
		} `json:"error"`
	}
	if err := json.Unmarshal(w.Body.Bytes(), &response); err != nil {
		t.Fatal(err)
	}
	var code, requestID string
	err = s.db.QueryRow("SELECT code,request_id FROM ops_events WHERE source='synthetic' AND kind='report' AND outcome='error'").Scan(&code, &requestID)
	if err != nil || code != "INTERNAL_ERROR" || code != response.Error.Code || requestID == "" || requestID != response.Error.RequestID {
		t.Fatalf("operation: %q %q (%v), response: %+v", code, requestID, err, response)
	}
}

func TestReportJobTelemetrySkipsCancelledAndSupersededJobs(t *testing.T) {
	s, err := New(Config{DatabasePath: t.TempDir() + "/db.sqlite3", DemoCode: "secret"})
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { s.Close() })
	child, _ := getSession(t, s, "child")
	if _, err := s.db.Exec("INSERT INTO report_jobs VALUES(?,'synthetic','current','2025-02-16','pending')", child); err != nil {
		t.Fatal(err)
	}
	if err := s.storeReportJobFailure(child, "synthetic", "obsolete", "INTERNAL_ERROR", "obsolete-id"); err != nil {
		t.Fatal(err)
	}
	if err := s.storeReportJobFailure(child, "synthetic", "current", "", "cancelled-id"); err != nil {
		t.Fatal(err)
	}
	var count int
	if err := s.db.QueryRow("SELECT count(*) FROM ops_events WHERE kind='report'").Scan(&count); err != nil || count != 0 {
		t.Fatalf("cancelled/superseded jobs recorded: %d (%v)", count, err)
	}
	if _, err := s.db.Exec("UPDATE report_jobs SET status='pending' WHERE child_id=?", child); err != nil {
		t.Fatal(err)
	}
	for _, requestID := range []string{"actual-id", "retried-id"} {
		if err := s.storeReportJobFailure(child, "synthetic", "current", "INTERNAL_ERROR", requestID); err != nil {
			t.Fatal(err)
		}
	}
	var id, status string
	if err := s.db.QueryRow("SELECT count(*),min(request_id) FROM ops_events WHERE kind='report' AND outcome='error'").Scan(&count, &id); err != nil || count != 1 || id != "actual-id" {
		t.Fatalf("stored job failure: %d %q (%v)", count, id, err)
	}
	if err := s.db.QueryRow("SELECT status FROM report_jobs WHERE child_id=?", child).Scan(&status); err != nil || status != "error" {
		t.Fatalf("mobile retry marker: %q (%v)", status, err)
	}
}

func TestUsageConsentRecordsOnlyConfirmedRevocations(t *testing.T) {
	s, err := New(Config{DatabasePath: t.TempDir() + "/db.sqlite3", DemoCode: "secret"})
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { s.Close() })
	_, childID, child := testFamily(t, s)
	for _, enabled := range []bool{false, false, true, true} {
		payload := map[string]any{"version": "v1", "scopes": []string{"usage"}, "enabled": enabled}
		if w := callJSON(t, s, http.MethodPut, "/v1/me/consent", child, payload); w.Code != http.StatusOK {
			t.Fatal(w.Body)
		}
	}
	for range 2 {
		if w := callJSON(t, s, http.MethodDelete, "/v1/me/activity-data", child, nil); w.Code != http.StatusOK {
			t.Fatal(w.Body)
		}
	}
	var count, attributed int
	err = s.db.QueryRow(
		"SELECT count(*),COUNT(CASE WHEN request_id IN (?,?) THEN 1 END) FROM ops_events WHERE kind='consent' AND source='shared' AND outcome='revoked'",
		childID, child,
	).Scan(&count, &attributed)
	if err != nil || count != 2 || attributed != 0 {
		t.Fatalf("consent records: %d, identified: %d (%v)", count, attributed, err)
	}
}
