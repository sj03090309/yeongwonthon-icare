package api

import (
	"encoding/json"
	"fmt"
	"net/http"
	"testing"
	"time"
)

func TestExtendedReportAccessAndCoverage(t *testing.T) {
	s, e := New(Config{DatabasePath: t.TempDir() + "/db", DemoCode: "secret"})
	if e != nil {
		t.Fatal(e)
	}
	t.Cleanup(func() { s.Close() })
	parent, childID, child := testFamily(t, s)
	day := time.Now().UTC().Format("2006-01-02")
	path := "/v1/children/" + childID + "/reports/extended?source=synthetic&period=weekly&end=" + day
	if w := callJSON(t, s, http.MethodGet, path, parent, nil); w.Code != 403 {
		t.Fatalf("basic: %d %s", w.Code, w.Body)
	}
	if w := billingPOST(s, "demo-checkout", parent, `{"planId":"blue"}`, "blue"); w.Code != 200 {
		t.Fatal(w.Body)
	}
	if w := postJSON(t, s, "/v1/activity/batches", child, sampleBatch("extended", 1000)); w.Code != 200 {
		t.Fatal(w.Body)
	}
	w := callJSON(t, s, http.MethodGet, path, parent, nil)
	var body struct {
		Coverage struct {
			ObservedDays int `json:"observedDays"`
			ExpectedDays int `json:"expectedDays"`
		} `json:"coverage"`
		Comparison *struct{} `json:"comparison"`
		Topics     []struct {
			DurationMs int64      `json:"durationMs"`
			Daily      []topicDay `json:"daily"`
		} `json:"topics"`
		Days       []observedDay      `json:"days"`
		Categories []categoryDuration `json:"categories"`
	}
	if e = json.Unmarshal(w.Body.Bytes(), &body); e != nil || w.Code != 200 || body.Coverage.ObservedDays != 1 || body.Coverage.ExpectedDays != 7 || body.Comparison != nil || len(body.Topics) == 0 || len(body.Days) != 7 || len(body.Topics[0].Daily) != 7 || len(body.Categories) == 0 {
		t.Fatalf("weekly: %d %s %v", w.Code, w.Body, e)
	}
	monthly := "/v1/children/" + childID + "/reports/extended?source=synthetic&period=monthly&end=" + day
	if w = callJSON(t, s, http.MethodGet, monthly, parent, nil); w.Code != 403 {
		t.Fatalf("blue monthly: %d %s", w.Code, w.Body)
	}
	if w = billingPOST(s, "demo-checkout", parent, `{"planId":"gold"}`, "gold"); w.Code != 200 {
		t.Fatal(w.Body)
	}
	if w = callJSON(t, s, http.MethodGet, monthly, parent, nil); w.Code != 200 {
		t.Fatalf("gold monthly: %d %s", w.Code, w.Body)
	}
	_, outsider := getSession(t, s, "parent")
	if w = billingPOST(s, "demo-checkout", outsider, `{"planId":"gold"}`, "other"); w.Code != 200 {
		t.Fatal(w.Body)
	}
	if w = callJSON(t, s, http.MethodGet, path, outsider, nil); w.Code != 403 {
		t.Fatalf("outsider: %d %s", w.Code, w.Body)
	}
	if w = callJSON(t, s, http.MethodPut, "/v1/me/consent", child, map[string]any{"version": "v1", "scopes": []string{"usage"}, "enabled": false}); w.Code != 200 {
		t.Fatal(w.Body)
	}
	if w = callJSON(t, s, http.MethodGet, path, parent, nil); w.Code != 403 {
		t.Fatalf("revoked: %d %s", w.Code, w.Body)
	}
}

func TestExtendedComparisonRequiresCompleteComparablePeriods(t *testing.T) {
	end := time.Date(2026, 11, 28, 0, 0, 0, 0, time.UTC)
	rows := make([]usageRow, 0, 14)
	for i := 0; i < 14; i++ {
		duration := int64((i + 1) * 1000)
		rows = append(rows, usageRow{ID: fmt.Sprintf("row-%d", i), LocalDate: end.AddDate(0, 0, -i).Format("2006-01-02"), Category: "game", DurationMs: &duration, Quality: "complete", fullDay: true, timeZone: "Asia/Seoul"})
	}
	current, prior := observePeriod(rows[:7]), observePeriod(rows[7:])
	if !current.fullyObserved(7) || !prior.fullyObserved(7) || current.Zone != prior.Zone {
		t.Fatal("complete observations should be comparable")
	}
	rows[0].Quality = "partial"
	if observePeriod(rows[:7]).fullyObserved(7) {
		t.Fatal("partial observation treated as complete")
	}
	rows[0].Quality = "complete"
	rows[1].timeZone = "UTC"
	if observePeriod(rows[:7]).fullyObserved(7) {
		t.Fatal("mixed time zones treated as complete")
	}
	if observePeriod(rows[:6]).fullyObserved(7) {
		t.Fatal("missing date treated as zero")
	}
}

func TestExtendedReportRecommendationsUseObservedEvidence(t *testing.T) {
	s, err := New(Config{DatabasePath: t.TempDir() + "/db", DemoCode: "secret"})
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { s.Close() })
	parent, childID, child := testFamily(t, s)
	if w := billingPOST(s, "demo-checkout", parent, `{"planId":"blue"}`, "recommendations"); w.Code != 200 {
		t.Fatal(w.Body)
	}
	if w := postJSON(t, s, "/v1/activity/batches", child, sampleBatch("recommendation", 1000)); w.Code != 200 {
		t.Fatal(w.Body)
	}
	day := sampleBatchEnd.Format("2006-01-02")
	w := callJSON(t, s, http.MethodGet, "/v1/children/"+childID+"/reports/extended?source=synthetic&period=weekly&end="+day, parent, nil)
	var body struct {
		Recommendations []struct {
			Message     string   `json:"message"`
			EvidenceIDs []string `json:"evidenceIds"`
		} `json:"recommendations"`
	}
	if err = json.Unmarshal(w.Body.Bytes(), &body); err != nil || w.Code != 200 || len(body.Recommendations) == 0 || body.Recommendations[0].Message == "" || len(body.Recommendations[0].EvidenceIDs) == 0 {
		t.Fatalf("recommendations: %d %s (%v)", w.Code, w.Body, err)
	}
}

func TestExtendedReportProvidesEvidenceBasedActivityAndExploration(t *testing.T) {
	s, err := New(Config{DatabasePath: t.TempDir() + "/db", DemoCode: "secret"})
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { s.Close() })
	parent, childID, child := testFamily(t, s)
	if w := billingPOST(s, "demo-checkout", parent, `{"planId":"blue"}`, "more-recommendations"); w.Code != 200 {
		t.Fatal(w.Body)
	}
	if w := postJSON(t, s, "/v1/activity/batches", child, sampleBatch("recommendation-kinds", 1000)); w.Code != 200 {
		t.Fatal(w.Body)
	}
	w := callJSON(t, s, http.MethodGet, "/v1/children/"+childID+"/reports/extended?source=synthetic&period=weekly&end="+sampleBatchEnd.Format("2006-01-02"), parent, nil)
	var result struct {
		Recommendations []struct {
			Kind        string   `json:"kind"`
			Message     string   `json:"message"`
			EvidenceIDs []string `json:"evidenceIds"`
		} `json:"recommendations"`
	}
	if err := json.Unmarshal(w.Body.Bytes(), &result); err != nil || w.Code != 200 {
		t.Fatalf("response: %d %s %v", w.Code, w.Body, err)
	}
	kinds := map[string]bool{}
	for _, item := range result.Recommendations {
		if item.Message == "" || len(item.EvidenceIDs) == 0 {
			t.Fatalf("missing evidence: %s", w.Body)
		}
		kinds[item.Kind] = true
	}
	for _, kind := range []string{"conversation", "activity", "explore"} {
		if !kinds[kind] {
			t.Fatalf("missing %s: %s", kind, w.Body)
		}
	}
}

func TestTopicChangesOnlyCompareCompleteMatchingPeriods(t *testing.T) {
	date := time.Date(2026, 11, 28, 0, 0, 0, 0, time.UTC)
	rows := make([]usageRow, 0, 14)
	for i := 0; i < 14; i++ {
		n := int64(1000)
		if i < 7 {
			n = 2000
		}
		rows = append(rows, usageRow{ID: fmt.Sprintf("trend-%d", i), LocalDate: date.AddDate(0, 0, -i).Format("2006-01-02"), Category: "game", DurationMs: &n, Quality: "complete", fullDay: true, timeZone: "UTC"})
	}
	current, previous := observePeriod(rows[:7]), observePeriod(rows[7:])
	comparison := comparePeriods(current, previous, 7, date.AddDate(0, 0, -13), date.AddDate(0, 0, -7))
	if comparison == nil || len(comparison.TopicChanges) != 1 || comparison.TopicChanges[0].DurationDifferenceMs != 7000 {
		t.Fatalf("comparison: %+v", comparison)
	}
	rows[0].Quality = "partial"
	if comparePeriods(observePeriod(rows[:7]), previous, 7, date, date) != nil {
		t.Fatal("partial period produced a trend")
	}
}
