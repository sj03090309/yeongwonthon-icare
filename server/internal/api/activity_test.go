package api

import (
	"bytes"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"
)

func testFamily(t *testing.T, s *Server) (string, string, string) {
	t.Helper()
	_, parent := getSession(t, s, "parent")
	childID, child := getSession(t, s, "child")
	w := postJSON(t, s, "/v1/families", parent, map[string]any{})
	if w.Code != 200 {
		t.Fatalf("family: %s", w.Body)
	}
	var family struct {
		ID string `json:"familyId"`
	}
	if err := json.Unmarshal(w.Body.Bytes(), &family); err != nil {
		t.Fatal(err)
	}
	w = postJSON(t, s, "/v1/families/"+family.ID+"/invites", parent, nil)
	var invite struct {
		Code string `json:"code"`
	}
	if err := json.Unmarshal(w.Body.Bytes(), &invite); err != nil {
		t.Fatal(err)
	}
	w = postJSON(t, s, "/v1/families/join", child, map[string]any{"code": invite.Code, "consentVersion": "v1", "scopes": []string{"usage"}})
	if w.Code != 200 {
		t.Fatalf("join: %s", w.Body)
	}
	return parent, childID, child
}

// Keep the sample's observation hour within one completed UTC day.
var sampleBatchEnd = time.Now().UTC().Truncate(24 * time.Hour).Add(-12 * time.Hour)

func sampleBatch(id string, duration int) map[string]any {
	end := sampleBatchEnd
	return map[string]any{"batchId": id, "deviceId": "device", "source": "synthetic", "consentVersion": "v1",
		"period": map[string]any{"from": end.Add(-time.Hour).Format(time.RFC3339), "to": end.Format(time.RFC3339), "timeZone": "UTC"},
		"usage":  []map[string]any{{"id": "u1", "localDate": end.Format("2006-01-02"), "appKey": "game", "category": "game", "durationMs": duration, "sessionCount": 1, "nightDurationMs": 0, "quality": "estimated"}}}
}

func TestActivitySnapshotsConsentAndPrivacy(t *testing.T) {
	s, err := New(Config{DatabasePath: t.TempDir() + "/db.sqlite3", DemoCode: "secret"})
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { s.Close() })
	parent, childID, child := testFamily(t, s)
	input := sampleBatch("batch-1", 1000)
	w := postJSON(t, s, "/v1/activity/batches", child, input)
	if w.Code != 200 {
		t.Fatalf("upload: %d %s", w.Code, w.Body)
	}
	var response struct {
		Duplicate bool `json:"duplicate"`
	}
	json.Unmarshal(w.Body.Bytes(), &response)
	if response.Duplicate {
		t.Fatal("first batch marked duplicate")
	}
	w = postJSON(t, s, "/v1/activity/batches", child, input)
	json.Unmarshal(w.Body.Bytes(), &response)
	if w.Code != 200 || !response.Duplicate {
		t.Fatalf("duplicate: %d %s", w.Code, w.Body)
	}
	w = postJSON(t, s, "/v1/activity/batches", child, sampleBatch("batch-2", 2000))
	if w.Code != 200 {
		t.Fatalf("replacement: %d %s", w.Code, w.Body)
	}
	day := input["usage"].([]map[string]any)[0]["localDate"].(string)
	path := fmt.Sprintf("/v1/children/%s/usage?from=%s&to=%s&source=synthetic", childID, day, day)
	w = callJSON(t, s, http.MethodGet, path, parent, nil)
	var result struct {
		Usage []struct {
			Duration int `json:"durationMs"`
		} `json:"usage"`
	}
	if err = json.Unmarshal(w.Body.Bytes(), &result); err != nil || w.Code != 200 || len(result.Usage) != 1 || result.Usage[0].Duration != 2000 {
		t.Fatalf("usage: %d %s %v", w.Code, w.Body, err)
	}
	_, stranger := getSession(t, s, "parent")
	if w = callJSON(t, s, http.MethodGet, path, stranger, nil); w.Code != 403 {
		t.Fatalf("stranger: %d %s", w.Code, w.Body)
	}
	if w = callJSON(t, s, http.MethodPut, "/v1/me/consent", child, map[string]any{"version": "v1", "scopes": []string{"usage"}, "enabled": false}); w.Code != 200 {
		t.Fatal(w.Body)
	}
	if w = postJSON(t, s, "/v1/activity/batches", child, sampleBatch("batch-3", 1000)); w.Code != 403 {
		t.Fatalf("revoked upload: %d", w.Code)
	}
	if w = callJSON(t, s, http.MethodGet, path, parent, nil); w.Code != 403 {
		t.Fatalf("revoked read: %d", w.Code)
	}
}

func TestOlderBatchCannotOverwriteNewerSnapshot(t *testing.T) {
	s, err := New(Config{DatabasePath: t.TempDir() + "/db.sqlite3", DemoCode: "secret"})
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { s.Close() })
	parent, childID, child := testFamily(t, s)
	day := time.Now().UTC().Truncate(24*time.Hour).AddDate(0, 0, -1)
	batch := func(id string, hours, duration int) map[string]any {
		return map[string]any{"batchId": id, "deviceId": "device", "source": "synthetic", "consentVersion": "v1", "period": map[string]string{"from": day.Format(time.RFC3339), "to": day.Add(time.Duration(hours) * time.Hour).Format(time.RFC3339), "timeZone": "UTC"}, "usage": []map[string]any{{"id": "u1", "localDate": day.Format("2006-01-02"), "appKey": "game", "category": "game", "durationMs": duration, "quality": "estimated"}}}
	}
	if w := postJSON(t, s, "/v1/activity/batches", child, batch("newer", 20, 2000)); w.Code != 200 {
		t.Fatal(w.Body)
	}
	if w := postJSON(t, s, "/v1/activity/batches", child, batch("older", 10, 1000)); w.Code != 200 {
		t.Fatal(w.Body)
	}
	path := fmt.Sprintf("/v1/children/%s/usage?from=%s&to=%s&source=synthetic", childID, day.Format("2006-01-02"), day.Format("2006-01-02"))
	w := callJSON(t, s, http.MethodGet, path, parent, nil)
	var response struct {
		Usage []struct {
			Duration int `json:"durationMs"`
		} `json:"usage"`
	}
	if err = json.Unmarshal(w.Body.Bytes(), &response); err != nil || w.Code != 200 || len(response.Usage) != 1 || response.Usage[0].Duration != 2000 {
		t.Fatalf("snapshot: %d %s (%v)", w.Code, w.Body, err)
	}
}

func TestPartialBatchCannotOverwriteCompleteDay(t *testing.T) {
	s, err := New(Config{DatabasePath: t.TempDir() + "/db.sqlite3", DemoCode: "secret"})
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { s.Close() })
	parent, childID, child := testFamily(t, s)
	day := time.Now().UTC().Truncate(24*time.Hour).AddDate(0, 0, -2)
	batch := func(id, quality string, start, end time.Time, duration int) map[string]any {
		return map[string]any{"batchId": id, "deviceId": "device", "source": "synthetic", "consentVersion": "v1", "period": map[string]string{"from": start.Format(time.RFC3339), "to": end.Format(time.RFC3339), "timeZone": "UTC"}, "usage": []map[string]any{{"id": "u1", "localDate": day.Format("2006-01-02"), "category": "game", "durationMs": duration, "quality": quality}}}
	}
	for _, b := range []map[string]any{
		batch("complete", "complete", day, day.AddDate(0, 0, 1), 2000),
		batch("partial", "partial", day.Add(time.Hour), day.AddDate(0, 0, 2), 1000),
	} {
		if w := postJSON(t, s, "/v1/activity/batches", child, b); w.Code != 200 {
			t.Fatal(w.Body)
		}
	}
	date := day.Format("2006-01-02")
	w := callJSON(t, s, http.MethodGet, fmt.Sprintf("/v1/children/%s/usage?from=%s&to=%s&source=synthetic", childID, date, date), parent, nil)
	var response struct {
		Usage []usageRow `json:"usage"`
	}
	if err := json.Unmarshal(w.Body.Bytes(), &response); err != nil || w.Code != 200 || len(response.Usage) != 1 || response.Usage[0].Quality != "complete" || *response.Usage[0].DurationMs != 2000 {
		t.Fatalf("complete snapshot lost: %d %s (%v)", w.Code, w.Body, err)
	}
}

func TestPartialQualitySurvivesUploadAndRead(t *testing.T) {
	s, err := New(Config{DatabasePath: t.TempDir() + "/db.sqlite3", DemoCode: "secret"})
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { s.Close() })
	parent, childID, child := testFamily(t, s)
	day := time.Now().UTC().Truncate(24*time.Hour).AddDate(0, 0, -1)
	b := map[string]any{"batchId": "partial-quality", "deviceId": "device", "source": "synthetic", "consentVersion": "v1", "period": map[string]string{"from": day.Format(time.RFC3339), "to": day.Add(time.Hour).Format(time.RFC3339), "timeZone": "UTC"}, "usage": []map[string]any{{"id": "u1", "localDate": day.Format("2006-01-02"), "category": "game", "durationMs": 1000, "quality": "partial"}}}
	if w := postJSON(t, s, "/v1/activity/batches", child, b); w.Code != 200 {
		t.Fatal(w.Body)
	}
	date := day.Format("2006-01-02")
	w := callJSON(t, s, http.MethodGet, fmt.Sprintf("/v1/children/%s/usage?from=%s&to=%s&source=synthetic", childID, date, date), parent, nil)
	var response struct {
		Usage []usageRow `json:"usage"`
	}
	if err := json.Unmarshal(w.Body.Bytes(), &response); err != nil || w.Code != 200 || len(response.Usage) != 1 || response.Usage[0].Quality != "partial" {
		t.Fatalf("partial quality lost: %d %s (%v)", w.Code, w.Body, err)
	}
}

func TestHistoricalUploadKeepsMostRecentReportPeriod(t *testing.T) {
	s, err := New(Config{DatabasePath: t.TempDir() + "/db.sqlite3", DemoCode: "secret"})
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { s.Close() })
	parent, childID, child := testFamily(t, s)
	latestDay := time.Now().UTC().Truncate(24*time.Hour).AddDate(0, 0, -1)
	batch := func(id string, day time.Time) map[string]any {
		return map[string]any{"batchId": id, "deviceId": "device", "source": "synthetic", "consentVersion": "v1", "period": map[string]string{"from": day.Format(time.RFC3339), "to": day.Add(time.Hour).Format(time.RFC3339), "timeZone": "UTC"}, "usage": []map[string]any{{"id": id, "localDate": day.Format("2006-01-02"), "category": "game", "durationMs": 1000, "quality": "estimated"}}}
	}
	if w := postJSON(t, s, "/v1/activity/batches", child, batch("recent", latestDay)); w.Code != 200 {
		t.Fatal(w.Body)
	}
	s.jobs.Wait()
	s.reportGate <- struct{}{}
	held := true
	defer func() {
		if held {
			<-s.reportGate
		}
	}()
	if w := postJSON(t, s, "/v1/activity/batches", child, batch("late", latestDay.AddDate(0, 0, -3))); w.Code != 200 {
		t.Fatal(w.Body)
	}
	var end string
	if err := s.db.QueryRow("SELECT period_end FROM report_jobs WHERE child_id=? AND source=?", childID, "synthetic").Scan(&end); err != nil || end != latestDay.Format("2006-01-02") {
		t.Fatalf("report period end: %s (%v)", end, err)
	}
	<-s.reportGate
	held = false
	s.jobs.Wait()
	w := callJSON(t, s, http.MethodGet, "/v1/children/"+childID+"/reports/latest?source=synthetic", parent, nil)
	var result report
	if err := json.Unmarshal(w.Body.Bytes(), &result); err != nil || w.Code != 200 || result.Period["to"] != end || len(result.Interests) != 1 || len(result.Interests[0].EvidenceIDs) != 2 {
		t.Fatalf("updated report: %d %s (%v)", w.Code, w.Body, err)
	}
}

func TestMidnightEndIsExcludedFromActivityPeriod(t *testing.T) {
	s, err := New(Config{DatabasePath: t.TempDir() + "/db.sqlite3", DemoCode: "secret"})
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { s.Close() })
	parent, childID, child := testFamily(t, s)
	zone, err := time.LoadLocation("Asia/Seoul")
	if err != nil {
		t.Fatal(err)
	}
	now := time.Now().In(zone)
	end := time.Date(now.Year(), now.Month(), now.Day(), 0, 0, 0, 0, zone)
	day := end.AddDate(0, 0, -1)
	batch := map[string]any{"batchId": "complete-day", "deviceId": "device", "source": "synthetic", "consentVersion": "v1", "period": map[string]string{"from": day.Format(time.RFC3339), "to": end.Format(time.RFC3339), "timeZone": "Asia/Seoul"}, "usage": []map[string]any{{"id": "u1", "localDate": day.Format("2006-01-02"), "category": "game", "durationMs": 1000, "quality": "complete"}}}
	if w := postJSON(t, s, "/v1/activity/batches", child, batch); w.Code != 200 {
		t.Fatal(w.Body)
	}
	s.jobs.Wait()
	w := callJSON(t, s, http.MethodGet, "/v1/children/"+childID+"/reports/latest?source=synthetic", parent, nil)
	var result report
	if err := json.Unmarshal(w.Body.Bytes(), &result); err != nil || w.Code != 200 || result.Period["to"] != day.Format("2006-01-02") {
		t.Fatalf("midnight report: %d %s (%v)", w.Code, w.Body, err)
	}
	batch["batchId"] = "outside-period"
	batch["usage"] = []map[string]any{{"id": "u2", "localDate": end.Format("2006-01-02"), "category": "game", "durationMs": 1000, "quality": "complete"}}
	if w = postJSON(t, s, "/v1/activity/batches", child, batch); w.Code != 422 {
		t.Fatalf("excluded day accepted: %d %s", w.Code, w.Body)
	}
}

func TestActivityRejectsInvalidAndDeletesData(t *testing.T) {
	s, err := New(Config{DatabasePath: t.TempDir() + "/db.sqlite3", DemoCode: "secret"})
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { s.Close() })
	_, _, child := testFamily(t, s)
	if w := postJSON(t, s, "/v1/activity/batches", child, sampleBatch("invalid", -1)); w.Code != 422 {
		t.Fatalf("negative: %d %s", w.Code, w.Body)
	}
	if w := postJSON(t, s, "/v1/activity/batches", child, sampleBatch("valid", 1000)); w.Code != 200 {
		t.Fatalf("valid: %d %s", w.Code, w.Body)
	}
	if w := callJSON(t, s, http.MethodDelete, "/v1/me/activity-data", child, nil); w.Code != 200 {
		t.Fatalf("delete: %d %s", w.Code, w.Body)
	}
	if w := postJSON(t, s, "/v1/activity/batches", child, sampleBatch("later", 1000)); w.Code != 403 {
		t.Fatalf("after deletion: %d", w.Code)
	}
}

func TestFutureActivityCanBeDistinguishedFromInvalidBatch(t *testing.T) {
	s, err := New(Config{DatabasePath: t.TempDir() + "/db.sqlite3", DemoCode: "secret"})
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { s.Close() })
	_, _, child := testFamily(t, s)
	future := sampleBatch("future", 1000)
	period := future["period"].(map[string]any)
	period["to"] = time.Now().UTC().Add(time.Hour).Format(time.RFC3339)
	w := postJSON(t, s, "/v1/activity/batches", child, future)
	if w.Code != 422 || !strings.Contains(w.Body.String(), "FUTURE_PERIOD") {
		t.Fatalf("future period: %d %s", w.Code, w.Body)
	}
	w = postJSON(t, s, "/v1/activity/batches", child, sampleBatch("invalid", -1))
	if w.Code != 422 || !strings.Contains(w.Body.String(), "INVALID_REQUEST") {
		t.Fatalf("invalid batch: %d %s", w.Code, w.Body)
	}
}

func TestConsentReenabledAfterDataDeletionDoesNotRestoreOldData(t *testing.T) {
	s, err := New(Config{DatabasePath: t.TempDir() + "/db.sqlite3", DemoCode: "secret"})
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { s.Close() })
	parent, childID, child := testFamily(t, s)
	batch := sampleBatch("before-delete", 1000)
	if w := postJSON(t, s, "/v1/activity/batches", child, batch); w.Code != 200 {
		t.Fatal(w.Body)
	}
	s.jobs.Wait()
	if w := callJSON(t, s, http.MethodDelete, "/v1/me/activity-data", child, nil); w.Code != 200 {
		t.Fatal(w.Body)
	}
	if w := callJSON(t, s, http.MethodPut, "/v1/me/consent", child, map[string]any{"version": "v1", "scopes": []string{"usage"}, "enabled": true}); w.Code != 200 {
		t.Fatal(w.Body)
	}
	day := batch["usage"].([]map[string]any)[0]["localDate"].(string)
	path := fmt.Sprintf("/v1/children/%s/usage?from=%s&to=%s&source=synthetic", childID, day, day)
	w := callJSON(t, s, http.MethodGet, path, parent, nil)
	var usage struct {
		Usage []usageRow `json:"usage"`
	}
	if err := json.Unmarshal(w.Body.Bytes(), &usage); err != nil || w.Code != 200 || len(usage.Usage) != 0 {
		t.Fatalf("deleted usage restored: %d %s (%v)", w.Code, w.Body, err)
	}
	w = callJSON(t, s, http.MethodGet, "/v1/children/"+childID+"/reports/latest?source=synthetic", parent, nil)
	var result struct {
		Status string `json:"status"`
	}
	if err := json.Unmarshal(w.Body.Bytes(), &result); err != nil || w.Code != 200 || result.Status != "empty" {
		t.Fatalf("deleted report restored: %d %s (%v)", w.Code, w.Body, err)
	}
	if w := postJSON(t, s, "/v1/activity/batches", child, sampleBatch("after-reenable", 2000)); w.Code != 200 {
		t.Fatalf("upload after consent: %d %s", w.Code, w.Body)
	}
}

func TestActivityRejectsUnknownTimeBands(t *testing.T) {
	s, err := New(Config{DatabasePath: t.TempDir() + "/db.sqlite3", DemoCode: "secret"})
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { s.Close() })
	_, _, child := testFamily(t, s)
	batch := sampleBatch("invalid-band", 1000)
	row := batch["usage"].([]map[string]any)[0]
	row["timeBands"] = map[string]int{"mornng": 1000}
	if w := postJSON(t, s, "/v1/activity/batches", child, batch); w.Code != 422 {
		t.Fatalf("unknown time band accepted: %d %s", w.Code, w.Body)
	}
	batch["batchId"] = "valid-band"
	row["timeBands"] = map[string]int{"morning": 1000, "afternoon": 0, "evening": 0, "night": 0}
	if w := postJSON(t, s, "/v1/activity/batches", child, batch); w.Code != 200 {
		t.Fatalf("valid time bands rejected: %d %s", w.Code, w.Body)
	}
}

func TestActivityRejectsDurationBeyondObservedDayInterval(t *testing.T) {
	s, err := New(Config{DatabasePath: t.TempDir() + "/db.sqlite3", DemoCode: "secret"})
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { s.Close() })
	_, _, child := testFamily(t, s)
	// Both ends of the interval across midnight must already have elapsed.
	day := time.Now().UTC().Truncate(24*time.Hour).AddDate(0, 0, -2)
	batch := map[string]any{"batchId": "too-long", "deviceId": "device", "source": "synthetic", "consentVersion": "v1", "period": map[string]string{"from": day.Add(23*time.Hour + 30*time.Minute).Format(time.RFC3339), "to": day.Add(24*time.Hour + 30*time.Minute).Format(time.RFC3339), "timeZone": "UTC"}, "usage": []map[string]any{{"id": "u1", "localDate": day.Format("2006-01-02"), "category": "game", "durationMs": 1800001, "quality": "estimated"}}}
	if w := postJSON(t, s, "/v1/activity/batches", child, batch); w.Code != 422 {
		t.Fatalf("duration exceeds observed part of day: %d %s", w.Code, w.Body)
	}
	batch["batchId"] = "within-range"
	batch["usage"].([]map[string]any)[0]["durationMs"] = 1800000
	if w := postJSON(t, s, "/v1/activity/batches", child, batch); w.Code != 200 {
		t.Fatalf("duration at observed limit: %d %s", w.Code, w.Body)
	}
}

func TestActivityRejectsOversizeAndInvalidTimezone(t *testing.T) {
	s, err := New(Config{DatabasePath: t.TempDir() + "/db.sqlite3", DemoCode: "secret"})
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { s.Close() })
	_, _, child := testFamily(t, s)
	data := bytes.Repeat([]byte(" "), 128*1024+1)
	req := httptest.NewRequest(http.MethodPost, "/v1/activity/batches", bytes.NewReader(data))
	req.Header.Set("Authorization", "Bearer "+child)
	w := httptest.NewRecorder()
	s.ServeHTTP(w, req)
	if w.Code != 413 {
		t.Fatalf("oversize: %d %s", w.Code, w.Body)
	}
	input := sampleBatch("bad-zone", 1000)
	input["period"].(map[string]any)["timeZone"] = "not/a-zone"
	if w = postJSON(t, s, "/v1/activity/batches", child, input); w.Code != 422 {
		t.Fatalf("timezone: %d %s", w.Code, w.Body)
	}
}

func TestEvidenceIDCannotIdentifyDifferentSnapshots(t *testing.T) {
	s, err := New(Config{DatabasePath: t.TempDir() + "/db.sqlite3", DemoCode: "secret"})
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { s.Close() })
	_, _, child := testFamily(t, s)
	first := sampleBatch("first", 1000)
	if w := postJSON(t, s, "/v1/activity/batches", child, first); w.Code != 200 {
		t.Fatal(w.Body)
	}
	second := sampleBatch("second", 2000)
	second["usage"].([]map[string]any)[0]["appKey"] = "different-app"
	if w := postJSON(t, s, "/v1/activity/batches", child, second); w.Code != 409 {
		t.Fatalf("ambiguous evidence ID accepted: %d %s", w.Code, w.Body)
	}
}

func TestUsageGoalIsNotReportedAsEnforced(t *testing.T) {
	s, err := New(Config{DatabasePath: t.TempDir() + "/db.sqlite3", DemoCode: "secret"})
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { s.Close() })
	parent, childID, child := testFamily(t, s)
	_, stranger := getSession(t, s, "parent")
	path := "/v1/children/" + childID + "/usage-goals"
	payload := map[string]any{"appKey": "game", "dailyLimitMs": 3600000}
	if w := callJSON(t, s, http.MethodPut, path, stranger, payload); w.Code != 403 {
		t.Fatalf("stranger: %d %s", w.Code, w.Body)
	}
	w := callJSON(t, s, http.MethodPut, path, parent, payload)
	var response struct {
		Enforced     bool `json:"enforced"`
		DailyLimitMs int  `json:"dailyLimitMs"`
	}
	if err := json.Unmarshal(w.Body.Bytes(), &response); err != nil || w.Code != 200 || response.Enforced || response.DailyLimitMs != 3600000 {
		t.Fatalf("goal: %d %s %v", w.Code, w.Body, err)
	}
	if w = callJSON(t, s, http.MethodPut, path, parent, map[string]any{"dailyLimitMs": -1}); w.Code != 422 {
		t.Fatalf("negative goal: %d %s", w.Code, w.Body)
	}
	if w = callJSON(t, s, http.MethodPut, "/v1/me/consent", child, map[string]any{"version": "v1", "scopes": []string{"usage"}, "enabled": false}); w.Code != 200 {
		t.Fatal(w.Body)
	}
	if w = callJSON(t, s, http.MethodPut, path, parent, payload); w.Code != 403 {
		t.Fatalf("revoked goal: %d %s", w.Code, w.Body)
	}
}

func TestParentReadsSavedUsageGoalsWithConsent(t *testing.T) {
	s, err := New(Config{DatabasePath: t.TempDir() + "/db.sqlite3", DemoCode: "secret"})
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { s.Close() })
	parent, childID, child := testFamily(t, s)
	path := "/v1/children/" + childID + "/usage-goals"
	if w := callJSON(t, s, http.MethodPut, path, parent, map[string]any{"appKey": "game", "dailyLimitMs": 3600000}); w.Code != 200 {
		t.Fatal(w.Body)
	}
	w := callJSON(t, s, http.MethodGet, path, parent, nil)
	var result struct {
		Goals []struct {
			AppKey       string `json:"appKey"`
			DailyLimitMs int64  `json:"dailyLimitMs"`
			Enforced     bool   `json:"enforced"`
		} `json:"goals"`
	}
	if err := json.Unmarshal(w.Body.Bytes(), &result); err != nil || w.Code != 200 || len(result.Goals) != 1 || result.Goals[0].AppKey != "game" || result.Goals[0].DailyLimitMs != 3600000 || result.Goals[0].Enforced {
		t.Fatalf("goals: %d %s (%v)", w.Code, w.Body, err)
	}
	_, outsider := getSession(t, s, "parent")
	if w = callJSON(t, s, http.MethodGet, path, outsider, nil); w.Code != 403 {
		t.Fatalf("unrelated parent: %d", w.Code)
	}
	if w = callJSON(t, s, http.MethodPut, "/v1/me/consent", child, map[string]any{"version": "v1", "scopes": []string{"usage"}, "enabled": false}); w.Code != 200 {
		t.Fatal(w.Body)
	}
	if w = callJSON(t, s, http.MethodGet, path, parent, nil); w.Code != 403 {
		t.Fatalf("revoked consent: %d", w.Code)
	}
}

func TestUsageGoalDistinguishesOverallAndAppKeys(t *testing.T) {
	s, err := New(Config{DatabasePath: t.TempDir() + "/db.sqlite3", DemoCode: "secret"})
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { s.Close() })
	parent, childID, _ := testFamily(t, s)
	path := "/v1/children/" + childID + "/usage-goals"
	if w := callJSON(t, s, http.MethodPut, path, parent, map[string]any{"dailyLimitMs": 1000}); w.Code != 200 {
		t.Fatal(w.Body)
	}
	if w := callJSON(t, s, http.MethodPut, path, parent, map[string]any{"appKey": "   ", "dailyLimitMs": 2000}); w.Code != 422 {
		t.Fatalf("whitespace key accepted: %d %s", w.Code, w.Body)
	}
	w := callJSON(t, s, http.MethodGet, path, parent, nil)
	var response struct {
		Goals []struct {
			AppKey *string `json:"appKey"`
			Limit  int     `json:"dailyLimitMs"`
		} `json:"goals"`
	}
	if err := json.Unmarshal(w.Body.Bytes(), &response); err != nil || w.Code != 200 || len(response.Goals) != 1 || response.Goals[0].AppKey != nil || response.Goals[0].Limit != 1000 {
		t.Fatalf("overall goal: %d %s (%v)", w.Code, w.Body, err)
	}
}
