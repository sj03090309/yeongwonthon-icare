package api

import (
	"encoding/json"
	"net/http"
	"strings"
	"testing"
)

func TestObservedAppMetadataFlowsToParentWithoutModelExposure(t *testing.T) {
	s, err := New(Config{DatabasePath: t.TempDir() + "/db.sqlite3", DemoCode: "secret"})
	if err != nil {
		t.Fatal(err)
	}
	defer s.Close()
	parent, childID, child := testFamily(t, s)
	batch := sampleBatch("metadata", 1000)
	row := batch["usage"].([]map[string]any)[0]
	row["appKey"], row["appName"], row["category"] = "opaque-app-key", "새로운 앱", "social"
	w := postJSON(t, s, "/v1/activity/batches", child, batch)
	if w.Code != http.StatusOK {
		t.Fatalf("upload: %d %s", w.Code, w.Body)
	}
	day := row["localDate"].(string)
	w = callJSON(t, s, http.MethodGet, "/v1/children/"+childID+"/usage?source=synthetic&from="+day+"&to="+day, parent, nil)
	if w.Code != http.StatusOK || !strings.Contains(w.Body.String(), "새로운 앱") {
		t.Fatalf("usage: %d %s", w.Code, w.Body)
	}
	w = postJSON(t, s, "/v1/children/"+childID+"/reports", parent, map[string]any{"source": "synthetic", "period": map[string]string{"from": day, "to": day}})
	if w.Code != http.StatusOK || !strings.Contains(w.Body.String(), "새로운 앱") {
		t.Fatalf("report: %d %s", w.Code, w.Body)
	}
	ms := int64(1000)
	data, _ := json.Marshal(modelInput([]usageRow{{ID: "private-id", AppKey: "opaque-app-key", AppName: "새로운 앱", Category: "social", DurationMs: &ms, LocalDate: day}}, sampleBatchEnd, "", nil))
	if strings.Contains(string(data), "새로운 앱") || strings.Contains(string(data), "opaque-app-key") {
		t.Fatalf("model leaked app: %s", data)
	}
}

func TestSameNamedAppsRemainDistinctInReports(t *testing.T) {
	ms := int64(1000)
	rows := []usageRow{
		{ID: "a", AppKey: "app-a", AppName: "같은 이름", Category: "game", DurationMs: &ms, LocalDate: "2026-11-28"},
		{ID: "b", AppKey: "app-b", AppName: "같은 이름", Category: "game", DurationMs: &ms, LocalDate: "2026-11-28"},
	}
	result := buildReport(rows, nil, "live", sampleBatchEnd)
	if len(result.Interests) != 2 {
		t.Fatalf("apps merged: %+v", result.Interests)
	}
}
