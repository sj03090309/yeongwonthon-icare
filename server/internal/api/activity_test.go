package api

import (
	"bytes"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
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

func sampleBatch(id string, duration int) map[string]any {
	end := time.Now().UTC().Add(-time.Minute)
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
	day := time.Now().UTC().Format("2006-01-02")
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
