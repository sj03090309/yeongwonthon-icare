package api

import (
	"encoding/json"
	"fmt"
	"net/http"
	"testing"
	"time"
)

func TestReportFallbackPrivacyAndDeletion(t *testing.T) {
	s, err := New(Config{DatabasePath: t.TempDir() + "/db.sqlite3", DemoCode: "secret"})
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { s.Close() })
	parent, childID, child := testFamily(t, s)
	if w := postJSON(t, s, "/v1/activity/batches", child, sampleBatch("one", 1000)); w.Code != 200 {
		t.Fatal(w.Body)
	}
	day := time.Now().UTC()
	payload := map[string]any{"source": "synthetic", "period": map[string]string{"from": day.AddDate(0, 0, -6).Format("2006-01-02"), "to": day.Format("2006-01-02")}}
	path := fmt.Sprintf("/v1/children/%s/reports", childID)
	w := postJSON(t, s, path, parent, payload)
	var result struct {
		Status       string `json:"status"`
		Source       string `json:"source"`
		AnalysisMode string `json:"analysisMode"`
		ModelStatus  string `json:"modelStatus"`
		Situation    struct {
			Kind string `json:"kind"`
		} `json:"situation"`
		Interests []struct {
			EvidenceIDs []string `json:"evidenceIds"`
		} `json:"interests"`
	}
	if err := json.Unmarshal(w.Body.Bytes(), &result); err != nil || w.Code != 200 || result.Status != "ready" || result.Source != "synthetic" || result.AnalysisMode != "rule_based" || result.ModelStatus != "unavailable" || result.Situation.Kind != "insufficient_baseline" || len(result.Interests) != 1 || len(result.Interests[0].EvidenceIDs) != 1 || result.Interests[0].EvidenceIDs[0] != "u1" {
		t.Fatalf("report: %d %s %v", w.Code, w.Body, err)
	}
	if w = callJSON(t, s, http.MethodGet, path+"/latest?source=synthetic", parent, nil); w.Code != 200 {
		t.Fatalf("latest: %d %s", w.Code, w.Body)
	}
	_, stranger := getSession(t, s, "parent")
	if w = callJSON(t, s, http.MethodGet, path+"/latest?source=synthetic", stranger, nil); w.Code != 403 {
		t.Fatalf("stranger: %d", w.Code)
	}
	if w = callJSON(t, s, http.MethodDelete, "/v1/me/activity-data", child, nil); w.Code != 200 {
		t.Fatalf("delete: %d", w.Code)
	}
	if w = callJSON(t, s, http.MethodGet, path+"/latest?source=synthetic", parent, nil); w.Code != 403 {
		t.Fatalf("deleted read: %d", w.Code)
	}
	var count int
	if err = s.db.QueryRow("SELECT count(*) FROM reports").Scan(&count); err != nil || count != 0 {
		t.Fatalf("reports remain: %d %v", count, err)
	}
}

func TestUploadAutomaticallyGeneratesReport(t *testing.T) {
	s, err := New(Config{DatabasePath: t.TempDir() + "/db.sqlite3", DemoCode: "secret"})
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { s.Close() })
	parent, childID, child := testFamily(t, s)
	if w := postJSON(t, s, "/v1/activity/batches", child, sampleBatch("one", 1000)); w.Code != 200 {
		t.Fatal(w.Body)
	}
	path := "/v1/children/" + childID + "/reports/latest?source=synthetic"
	deadline := time.Now().Add(3 * time.Second)
	for time.Now().Before(deadline) {
		w := callJSON(t, s, http.MethodGet, path, parent, nil)
		var result struct {
			Status string `json:"status"`
		}
		if err := json.Unmarshal(w.Body.Bytes(), &result); err == nil && w.Code == 200 && result.Status == "ready" {
			return
		}
		time.Sleep(10 * time.Millisecond)
	}
	t.Fatal("automatic report did not become ready")
}

func TestPendingReportJobResumesAfterRestart(t *testing.T) {
	path := t.TempDir() + "/db.sqlite3"
	s, err := New(Config{DatabasePath: path, DemoCode: "secret"})
	if err != nil {
		t.Fatal(err)
	}
	parent, childID, child := testFamily(t, s)
	if w := postJSON(t, s, "/v1/activity/batches", child, sampleBatch("one", 1000)); w.Code != 200 {
		t.Fatal(w.Body)
	}
	// Wait for the initial automatic job, then simulate a committed pending job.
	deadline := time.Now().Add(3 * time.Second)
	for {
		var count int
		if err = s.db.QueryRow("SELECT count(*) FROM report_jobs").Scan(&count); err != nil {
			t.Fatal(err)
		}
		if count == 0 {
			break
		}
		if time.Now().After(deadline) {
			t.Fatal("initial job did not finish")
		}
		time.Sleep(10 * time.Millisecond)
	}
	day := time.Now().UTC().Format("2006-01-02")
	if _, err = s.db.Exec("DELETE FROM reports WHERE child_id=?", childID); err != nil {
		t.Fatal(err)
	}
	if _, err = s.db.Exec("INSERT INTO report_jobs VALUES(?,?,?,?,?)", childID, "synthetic", "restart-job", day, "pending"); err != nil {
		t.Fatal(err)
	}
	if err = s.Close(); err != nil {
		t.Fatal(err)
	}
	s, err = New(Config{DatabasePath: path, DemoCode: "secret"})
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { s.Close() })
	deadline = time.Now().Add(3 * time.Second)
	for time.Now().Before(deadline) {
		w := callJSON(t, s, http.MethodGet, "/v1/children/"+childID+"/reports/latest?source=synthetic", parent, nil)
		var result report
		if json.Unmarshal(w.Body.Bytes(), &result) == nil && result.Status == "ready" {
			return
		}
		time.Sleep(10 * time.Millisecond)
	}
	t.Fatal("persisted job did not resume")
}
