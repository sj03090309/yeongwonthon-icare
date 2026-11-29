package api

import (
	"encoding/json"
	"fmt"
	"net/http"
	"strings"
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
		Actions []struct {
			Kind        string   `json:"kind"`
			Title       string   `json:"title"`
			EvidenceIDs []string `json:"evidenceIds"`
		} `json:"actions"`
	}
	if err := json.Unmarshal(w.Body.Bytes(), &result); err != nil || w.Code != 200 || result.Status != "ready" || result.Source != "synthetic" || result.AnalysisMode != "rule_based" || result.ModelStatus != "unavailable" || result.Situation.Kind != "insufficient_baseline" || len(result.Interests) != 1 || len(result.Interests[0].EvidenceIDs) != 1 || result.Interests[0].EvidenceIDs[0] != "u1" {
		t.Fatalf("report: %d %s %v", w.Code, w.Body, err)
	}
	if len(result.Actions) == 0 || result.Actions[0].Kind != "conversation" || result.Actions[0].Title == "" || len(result.Actions[0].EvidenceIDs) != 1 || result.Actions[0].EvidenceIDs[0] != "u1" {
		t.Fatalf("fallback conversation lacks evidence: %s", w.Body)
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

func TestPartialDayDoesNotProduceDailyComparison(t *testing.T) {
	s, err := New(Config{DatabasePath: t.TempDir() + "/db.sqlite3", DemoCode: "secret"})
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { s.Close() })
	parent, childID, child := testFamily(t, s)
	day := time.Now().UTC().Truncate(24*time.Hour).AddDate(0, 0, -1)
	rows := make([]map[string]any, 0, 7)
	for i := 7; i > 0; i-- {
		rows = append(rows, map[string]any{"id": fmt.Sprintf("baseline-%d", i), "localDate": day.AddDate(0, 0, -i).Format("2006-01-02"), "category": "game", "durationMs": 7200000, "nightDurationMs": 0, "timeBands": map[string]int{"morning": 7200000}, "quality": "complete"})
	}
	batch := func(id string, from, to time.Time, usage []map[string]any) map[string]any {
		return map[string]any{"batchId": id, "deviceId": "device", "source": "synthetic", "consentVersion": "v1", "period": map[string]string{"from": from.Format(time.RFC3339), "to": to.Format(time.RFC3339), "timeZone": "UTC"}, "usage": usage}
	}
	if w := postJSON(t, s, "/v1/activity/batches", child, batch("baseline", day.AddDate(0, 0, -7), day, rows)); w.Code != 200 {
		t.Fatal(w.Body)
	}
	partial := []map[string]any{{"id": "partial", "localDate": day.Format("2006-01-02"), "category": "game", "durationMs": 1000, "nightDurationMs": 0, "timeBands": map[string]int{"morning": 1000}, "quality": "complete"}}
	if w := postJSON(t, s, "/v1/activity/batches", child, batch("partial", day, day.Add(time.Hour), partial)); w.Code != 200 {
		t.Fatal(w.Body)
	}
	w := postJSON(t, s, "/v1/children/"+childID+"/reports", parent, map[string]any{"source": "synthetic", "period": map[string]string{"from": day.AddDate(0, 0, -6).Format("2006-01-02"), "to": day.Format("2006-01-02")}})
	var result report
	if err := json.Unmarshal(w.Body.Bytes(), &result); err != nil || w.Code != 200 || result.Situation["kind"] != "insufficient_baseline" {
		t.Fatalf("partial comparison: %d %s (%v)", w.Code, w.Body, err)
	}
	if w = postJSON(t, s, "/v1/activity/batches", child, batch("full", day, day.AddDate(0, 0, 1), partial)); w.Code != 200 {
		t.Fatal(w.Body)
	}
	w = postJSON(t, s, "/v1/children/"+childID+"/reports", parent, map[string]any{"source": "synthetic", "period": map[string]string{"from": day.AddDate(0, 0, -6).Format("2006-01-02"), "to": day.Format("2006-01-02")}})
	if err := json.Unmarshal(w.Body.Bytes(), &result); err != nil || w.Code != 200 || result.Situation["kind"] != "usage_decrease" {
		t.Fatalf("complete comparison: %d %s (%v)", w.Code, w.Body, err)
	}
	usagePath := fmt.Sprintf("/v1/children/%s/usage?from=%s&to=%s&source=synthetic", childID, day.Format("2006-01-02"), day.Format("2006-01-02"))
	w = callJSON(t, s, http.MethodGet, usagePath, parent, nil)
	var usage struct {
		Usage []map[string]any `json:"usage"`
	}
	if err := json.Unmarshal(w.Body.Bytes(), &usage); err != nil || w.Code != 200 || len(usage.Usage) != 1 {
		t.Fatalf("usage: %d %s (%v)", w.Code, w.Body, err)
	}
	if _, ok := usage.Usage[0]["fullDay"]; ok {
		t.Fatal("internal coverage leaked in usage response")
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
	batch := sampleBatch("one", 1000)
	if w := postJSON(t, s, "/v1/activity/batches", child, batch); w.Code != 200 {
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
	day := batch["usage"].([]map[string]any)[0]["localDate"].(string)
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

func TestPublicAppAliasesAreGroupedIntoOneTopic(t *testing.T) {
	duration := int64(3600000)
	sessions := int64(1)
	rows := []usageRow{
		{ID: "u1", LocalDate: "2026-11-27", AppKey: "minecraft", AppName: "마인크래프트", Category: "game", DurationMs: &duration, SessionCount: &sessions},
		{ID: "u2", LocalDate: "2026-11-28", AppKey: "minecraft", AppName: "마인크래프트", Category: "game", DurationMs: &duration, SessionCount: &sessions},
	}
	result := buildReport(rows, nil, "synthetic", time.Date(2026, 11, 28, 0, 0, 0, 0, time.UTC))
	if len(result.Interests) != 1 || result.Interests[0].Keyword != "마인크래프트" || len(result.Interests[0].EvidenceIDs) != 2 || result.Interests[0].Score != 100 {
		t.Fatalf("aliases were not grouped: %+v", result.Interests)
	}
}

func TestInterestConfidenceUsesObservedDaysAndTopicSpecificity(t *testing.T) {
	end := time.Date(2026, 11, 28, 0, 0, 0, 0, time.UTC)
	duration := int64(1000)
	for _, tc := range []struct {
		days      int
		app, want string
	}{
		{2, "minecraft", "low"}, {3, "minecraft", "medium"}, {7, "minecraft", "high"}, {7, "unknown", "low"},
	} {
		t.Run(fmt.Sprintf("%s-%d", tc.app, tc.days), func(t *testing.T) {
			rows := make([]usageRow, 0, tc.days)
			for i := 0; i < tc.days; i++ {
				rows = append(rows, usageRow{ID: fmt.Sprintf("u%d", i), LocalDate: end.AddDate(0, 0, -i).Format("2006-01-02"), AppKey: tc.app, AppName: map[string]string{"minecraft": "마인크래프트"}[tc.app], Category: "game", DurationMs: &duration})
			}
			got := buildReport(rows, nil, "synthetic", end)
			if len(got.Interests) != 1 || got.Interests[0].Confidence != tc.want {
				t.Fatalf("confidence: %+v, want %s", got.Interests, tc.want)
			}
		})
	}
}

func TestModelEnrichmentPreservesInterestConfidence(t *testing.T) {
	end := time.Date(2026, 11, 28, 0, 0, 0, 0, time.UTC)
	duration := int64(1000)
	rows := make([]usageRow, 0, 7)
	ids := make([]string, 0, 7)
	for i := 0; i < 7; i++ {
		rows = append(rows, usageRow{ID: fmt.Sprintf("u%d", i), LocalDate: end.AddDate(0, 0, -i).Format("2006-01-02"), AppKey: "minecraft", AppName: "마인크래프트", Category: "game", DurationMs: &duration})
		ids = append(ids, fmt.Sprintf("e%d", i+1))
	}
	base := buildReport(rows, nil, "synthetic", end)
	result, err := enrichReport(base, rows, ModelOutput{Interests: []ModelInterest{{Keyword: "마인크래프트", Category: "게임", EvidenceIDs: ids, Description: "관측된 게임"}}, Actions: []ModelAction{}, RelatedTopics: []string{}, Limits: []string{}})
	if err != nil || len(result.Interests) != 1 || result.Interests[0].Confidence != "high" {
		t.Fatalf("model result: %+v (%v)", result.Interests, err)
	}
}

func TestSituationDoesNotTreatMissingSignalsAsZero(t *testing.T) {
	end := time.Date(2026, 11, 28, 0, 0, 0, 0, time.UTC)
	duration := int64(3600000)
	rows := make([]usageRow, 0, 8)
	for i := 7; i >= 0; i-- {
		rows = append(rows, usageRow{ID: fmt.Sprintf("u%d", i), LocalDate: end.AddDate(0, 0, -i).Format("2006-01-02"), Category: "game", DurationMs: &duration, Quality: "complete"})
	}
	result := buildReport(rows[1:], rows, "synthetic", end)
	if got := result.Situation["kind"]; got != "insufficient_baseline" {
		t.Fatalf("missing night and time-band observations produced %v", got)
	}
}

func TestSituationUsesSevenCompleteDaysAndPriority(t *testing.T) {
	end := time.Date(2026, 11, 28, 0, 0, 0, 0, time.UTC)
	baseDuration, baseNight := int64(3600000), int64(600000)
	history := make([]usageRow, 0, 8)
	for i := 7; i > 0; i-- {
		history = append(history, usageRow{ID: fmt.Sprintf("u%d", i), LocalDate: end.AddDate(0, 0, -i).Format("2006-01-02"), Category: "game", DurationMs: &baseDuration, NightDurationMs: &baseNight, TimeBands: map[string]int64{"morning": 3000000, "night": 600000}, Quality: "complete", fullDay: true, timeZone: "UTC"})
	}
	cases := []struct {
		name            string
		duration, night int64
		bands           map[string]int64
		want            string
	}{
		{"night takes priority", 7200000, 3000000, map[string]int64{"morning": 4200000, "night": 3000000}, "night_increase"},
		{"usage increases", 7200000, 600000, map[string]int64{"morning": 6600000, "night": 600000}, "usage_increase"},
		{"usage decreases", 900000, 300000, map[string]int64{"morning": 600000, "night": 300000}, "usage_decrease"},
		{"routine changes", 3600000, 600000, map[string]int64{"afternoon": 3000000, "night": 600000}, "routine_shift"},
		{"stable", 3600000, 600000, map[string]int64{"morning": 3000000, "night": 600000}, "stable"},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			today := usageRow{ID: "today", LocalDate: end.Format("2006-01-02"), Category: "game", DurationMs: &tc.duration, NightDurationMs: &tc.night, TimeBands: tc.bands, Quality: "complete", fullDay: true, timeZone: "UTC"}
			all := append(append([]usageRow{}, history...), today)
			result := buildReport(all[1:], all, "synthetic", end)
			if got := result.Situation["kind"]; got != tc.want {
				t.Fatalf("got %v, want %s", got, tc.want)
			}
		})
	}
}

func TestSituationMessageDescribesObservedPattern(t *testing.T) {
	for _, kind := range []string{"night_increase", "usage_increase", "usage_decrease", "routine_shift", "stable", "insufficient_baseline"} {
		message := situationMessage(kind)
		if message == "" || (kind != "insufficient_baseline" && message == situationMessage("insufficient_baseline")) {
			t.Fatalf("missing message for %s: %q", kind, message)
		}
	}
	if situationMessage("usage_increase") == situationMessage("usage_decrease") {
		t.Fatal("increase and decrease must be distinguishable")
	}
}

func TestRoutineShiftIncludesBandsMissingFromCurrentDay(t *testing.T) {
	end := time.Date(2026, 11, 28, 0, 0, 0, 0, time.UTC)
	duration, night := int64(3600000), int64(0)
	history := []usageRow{}
	for i := 7; i > 0; i-- {
		history = append(history, usageRow{LocalDate: end.AddDate(0, 0, -i).Format("2006-01-02"), DurationMs: &duration, NightDurationMs: &night, TimeBands: map[string]int64{"morning": 1440000, "afternoon": 2160000}, Quality: "complete", fullDay: true, timeZone: "UTC"})
	}
	today := usageRow{LocalDate: end.Format("2006-01-02"), DurationMs: &duration, NightDurationMs: &night, TimeBands: map[string]int64{"afternoon": 2880000, "evening": 720000}, Quality: "complete", fullDay: true, timeZone: "UTC"}
	history = append(history, today)
	result := buildReport([]usageRow{today}, history, "synthetic", end)
	if result.Situation["kind"] != "routine_shift" {
		t.Fatalf("missing baseline band: %+v", result.Situation)
	}
}

func TestSituationComparisonIncludesOnlyRelevantEvidence(t *testing.T) {
	end := time.Date(2026, 11, 28, 0, 0, 0, 0, time.UTC)
	duration, night := int64(3600000), int64(0)
	history := []usageRow{}
	for i := 7; i >= 0; i-- {
		history = append(history, usageRow{ID: fmt.Sprintf("day-%d", i), LocalDate: end.AddDate(0, 0, -i).Format("2006-01-02"), DurationMs: &duration, NightDurationMs: &night, TimeBands: map[string]int64{"morning": duration}, Quality: "complete", fullDay: true, timeZone: "UTC"})
	}
	history = append(history, usageRow{ID: "outside", LocalDate: end.AddDate(0, 0, -8).Format("2006-01-02"), DurationMs: &duration})
	result := buildReport(history[1:8], history, "synthetic", end)
	ids, ok := result.Situation["evidenceIds"].([]string)
	if !ok || len(ids) != 8 {
		t.Fatalf("missing comparison evidence: %+v", result.Situation)
	}
	for _, id := range ids {
		if id == "outside" {
			t.Fatalf("unrelated evidence: %v", ids)
		}
	}
	history[0].fullDay = false
	result = buildReport(history[1:8], history, "synthetic", end)
	if ids := result.Situation["evidenceIds"].([]string); result.Situation["kind"] != "insufficient_baseline" || len(ids) != 0 {
		t.Fatalf("unavailable comparison: %+v", result.Situation)
	}
}

func TestSituationUsesSameTimeCumulativeSnapshots(t *testing.T) {
	end := time.Date(2026, 11, 28, 0, 0, 0, 0, time.UTC)
	duration, night := int64(7200000), int64(0)
	history := []usageRow{}
	for i := 7; i >= 0; i-- {
		atCutoff := int64(1800000)
		if i == 0 {
			atCutoff = 5400000
		}
		history = append(history, usageRow{ID: fmt.Sprintf("u%d", i), LocalDate: end.AddDate(0, 0, -i).Format("2006-01-02"), DurationMs: &duration, NightDurationMs: &night, TimeBands: map[string]int64{"morning": duration}, Quality: "complete", Comparison: &comparisonUsage{Until: "15:00", DurationMs: &atCutoff, NightDurationMs: &night, TimeBands: map[string]int64{"morning": atCutoff}}, timeZone: "Asia/Seoul"})
	}
	result := buildReport(history[1:], history, "synthetic", end)
	if result.Situation["kind"] != "usage_increase" {
		t.Fatalf("matched comparison: %+v", result.Situation)
	}
	if result.modelComparison == nil || result.modelComparison.Basis != "same_time" || result.modelComparison.CurrentDurationMs != 5400000 || result.modelComparison.BaselineDurationMs != 1800000 {
		t.Fatalf("same-time aggregates: %+v", result.modelComparison)
	}
	history[1].Comparison.Until = "14:00"
	result = buildReport(history[1:], history, "synthetic", end)
	if result.Situation["kind"] != "insufficient_baseline" {
		t.Fatalf("mismatched cutoff: %+v", result.Situation)
	}
	history[1].Comparison.Until = "15:00"
	history[1].timeZone = "UTC"
	result = buildReport(history[1:], history, "synthetic", end)
	if result.Situation["kind"] != "insufficient_baseline" {
		t.Fatalf("mismatched timezone: %+v", result.Situation)
	}
}

func TestFullDayComparisonRejectsMixedTimeZones(t *testing.T) {
	end := time.Date(2026, 11, 28, 0, 0, 0, 0, time.UTC)
	duration, night := int64(3600000), int64(0)
	rows := []usageRow{}
	for i := 7; i >= 0; i-- {
		rows = append(rows, usageRow{ID: fmt.Sprintf("u%d", i), LocalDate: end.AddDate(0, 0, -i).Format("2006-01-02"), DurationMs: &duration, NightDurationMs: &night, TimeBands: map[string]int64{"morning": duration}, Quality: "complete", fullDay: true, timeZone: "Asia/Seoul"})
	}
	rows[0].timeZone = "UTC"
	result := buildReport(rows[1:], rows, "synthetic", end)
	if result.Situation["kind"] != "insufficient_baseline" {
		t.Fatalf("mixed time zones compared: %+v", result.Situation)
	}
}

func TestSameTimeComparisonThroughActivityAPI(t *testing.T) {
	s, err := New(Config{DatabasePath: t.TempDir() + "/db.sqlite3", DemoCode: "secret"})
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { s.Close() })
	parent, childID, child := testFamily(t, s)
	day := time.Now().UTC().Truncate(24*time.Hour).AddDate(0, 0, -1)
	row := func(id string, date time.Time, duration, partial int) map[string]any {
		return map[string]any{"id": id, "localDate": date.Format("2006-01-02"), "category": "game", "durationMs": duration, "nightDurationMs": 0, "timeBands": map[string]int{"morning": duration}, "quality": "complete", "comparison": map[string]any{"until": "15:00", "durationMs": partial, "nightDurationMs": 0, "timeBands": map[string]int{"morning": partial}}}
	}
	batch := func(id string, from, to time.Time, rows []map[string]any) map[string]any {
		return map[string]any{"batchId": id, "deviceId": "device", "source": "synthetic", "consentVersion": "v1", "period": map[string]string{"from": from.Format(time.RFC3339), "to": to.Format(time.RFC3339), "timeZone": "UTC"}, "usage": rows}
	}
	baseline := []map[string]any{}
	for i := 7; i > 0; i-- {
		baseline = append(baseline, row(fmt.Sprintf("baseline-%d", i), day.AddDate(0, 0, -i), 7200000, 1800000))
	}
	if w := postJSON(t, s, "/v1/activity/batches", child, batch("base", day.AddDate(0, 0, -7), day, baseline)); w.Code != 200 {
		t.Fatal(w.Body)
	}
	current := row("current", day, 5400000, 5400000)
	if w := postJSON(t, s, "/v1/activity/batches", child, batch("today", day, day.Add(15*time.Hour), []map[string]any{current})); w.Code != 200 {
		t.Fatal(w.Body)
	}
	w := postJSON(t, s, "/v1/children/"+childID+"/reports", parent, map[string]any{"source": "synthetic", "period": map[string]string{"from": day.AddDate(0, 0, -6).Format("2006-01-02"), "to": day.Format("2006-01-02")}})
	var result report
	if err := json.Unmarshal(w.Body.Bytes(), &result); err != nil || w.Code != 200 || result.Situation["kind"] != "usage_increase" {
		t.Fatalf("same-time report: %d %s (%v)", w.Code, w.Body, err)
	}
	updated := row("current", day, 5400000, 1800000)
	if w = postJSON(t, s, "/v1/activity/batches", child, batch("impossible", day, day.Add(15*time.Hour), []map[string]any{updated})); w.Code != 422 {
		t.Fatalf("usage after cutoff exceeds remaining period: %d %s", w.Code, w.Body)
	}
	if w = postJSON(t, s, "/v1/activity/batches", child, batch("corrected", day, day.Add(16*time.Hour), []map[string]any{updated})); w.Code != 200 {
		t.Fatal(w.Body)
	}
	w = postJSON(t, s, "/v1/children/"+childID+"/reports", parent, map[string]any{"source": "synthetic", "period": map[string]string{"from": day.AddDate(0, 0, -6).Format("2006-01-02"), "to": day.Format("2006-01-02")}})
	if err := json.Unmarshal(w.Body.Bytes(), &result); err != nil || w.Code != 200 || result.Situation["kind"] != "stable" {
		t.Fatalf("changed cutoff must refresh report: %d %s (%v)", w.Code, w.Body, err)
	}
	bad := row("bad", day, 5400000, 5400000)
	bad["comparison"].(map[string]any)["until"] = "16:00"
	if w := postJSON(t, s, "/v1/activity/batches", child, batch("invalid", day, day.Add(15*time.Hour), []map[string]any{bad})); w.Code != 422 {
		t.Fatalf("unobserved cutoff accepted: %d %s", w.Code, w.Body)
	}
	badNight := row("bad-night", day, 5400000, 1800000)
	badNight["nightDurationMs"] = 4000000
	if w := postJSON(t, s, "/v1/activity/batches", child, batch("invalid-night", day, day.Add(16*time.Hour), []map[string]any{badNight})); w.Code != 422 {
		t.Fatalf("night usage after cutoff exceeds total usage after cutoff: %d %s", w.Code, w.Body)
	}
}

func TestPartialSameTimeComparisonIsClearlyQualified(t *testing.T) {
	end := time.Date(2026, 11, 28, 0, 0, 0, 0, time.UTC)
	history := []usageRow{}
	for i := 7; i >= 0; i-- {
		duration, night := int64(1800000), int64(0)
		if i == 0 {
			duration = 5400000
		}
		history = append(history, usageRow{ID: fmt.Sprint(i), LocalDate: end.AddDate(0, 0, -i).Format("2006-01-02"), DurationMs: &duration, NightDurationMs: &night, TimeBands: map[string]int64{"morning": duration}, Quality: "partial", Comparison: &comparisonUsage{Until: "15:00", DurationMs: &duration, NightDurationMs: &night, TimeBands: map[string]int64{"morning": duration}}, timeZone: "Asia/Seoul"})
	}
	result := buildReport(history[1:], history, "live", end)
	if result.Situation["kind"] != "usage_increase" || result.Situation["observation"] != "partial" || !strings.Contains(result.Situation["message"].(string), "부분") {
		t.Fatalf("partial comparison not qualified: %+v", result.Situation)
	}
	history[1].Comparison.Until = "14:00"
	if got := buildReport(history[1:], history, "live", end).Situation["kind"]; got != "insufficient_baseline" {
		t.Fatalf("mismatched cutoff: %v", got)
	}
}

func TestCuratedPublicTopics(t *testing.T) {
	for _, tc := range []struct{ key, category, topic string }{
		{"roblox", "game", "게임"},
		{"brawlstars", "game", "게임"},
		{"youtube_kids", "content", "영상"},
		{"naver_webtoon", "content", "영상"}, {"duolingo", "education", "교육"}, {"youtube", "content", "영상"},
	} {
		topic, _ := publicTopic(usageRow{AppKey: tc.key, Category: tc.category})
		if topic != tc.topic {
			t.Errorf("%s: got %s", tc.key, topic)
		}
		wrong, category := publicTopic(usageRow{AppKey: tc.key, Category: "other"})
		if wrong != category {
			t.Errorf("unmatched category exposed %s", wrong)
		}
	}
}

func TestPartialLiveSnapshotsThroughActivityAPI(t *testing.T) {
	s, err := New(Config{DatabasePath: t.TempDir() + "/db.sqlite3", DemoCode: "secret"})
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { s.Close() })
	parent, childID, child := testFamily(t, s)
	day := time.Now().UTC().Truncate(24*time.Hour).AddDate(0, 0, -1)
	for i := 7; i >= 0; i-- {
		date := day.AddDate(0, 0, -i)
		duration := 1800000
		if i == 0 {
			duration = 5400000
		}
		row := map[string]any{"id": fmt.Sprintf("row-%d", i), "localDate": date.Format("2006-01-02"), "appKey": "roblox", "appName": "로블록스", "category": "game", "durationMs": duration, "nightDurationMs": 0, "timeBands": map[string]int{"morning": duration}, "quality": "partial", "comparison": map[string]any{"until": "15:00", "durationMs": duration, "nightDurationMs": 0, "timeBands": map[string]int{"morning": duration}}}
		end := date.Add(24 * time.Hour)
		if i == 0 {
			end = date.Add(15 * time.Hour)
		}
		batch := map[string]any{"batchId": fmt.Sprintf("batch-%d", i), "deviceId": "device", "source": "live", "consentVersion": "v1", "period": map[string]string{"from": date.Format(time.RFC3339), "to": end.Format(time.RFC3339), "timeZone": "UTC"}, "usage": []map[string]any{row}}
		if w := postJSON(t, s, "/v1/activity/batches", child, batch); w.Code != 200 {
			t.Fatalf("upload %d: %d %s", i, w.Code, w.Body)
		}
	}
	w := postJSON(t, s, "/v1/children/"+childID+"/reports", parent, map[string]any{"source": "live", "period": map[string]string{"from": day.AddDate(0, 0, -6).Format("2006-01-02"), "to": day.Format("2006-01-02")}})
	var result report
	if err := json.Unmarshal(w.Body.Bytes(), &result); err != nil || w.Code != 200 || result.Situation["kind"] != "usage_increase" || result.Situation["observation"] != "partial" || len(result.Interests) != 1 || result.Interests[0].Keyword != "로블록스" {
		t.Fatalf("partial live report: %d %s (%v)", w.Code, w.Body, err)
	}
}

func TestPartialCompletedDaysProvideHistoricalFallback(t *testing.T) {
	end := time.Date(2026, 11, 28, 0, 0, 0, 0, time.UTC)
	history := []usageRow{}
	for i := 8; i >= 1; i-- {
		duration, night := int64(1800000), int64(0)
		if i == 1 {
			duration = 5400000
		}
		history = append(history, usageRow{ID: fmt.Sprint(i), LocalDate: end.AddDate(0, 0, -i).Format("2006-01-02"), DurationMs: &duration, NightDurationMs: &night, TimeBands: map[string]int64{"morning": duration}, Quality: "partial", fullDay: true, timeZone: "UTC"})
	}
	today, night := int64(1000), int64(0)
	history = append(history, usageRow{ID: "today", LocalDate: end.Format("2006-01-02"), DurationMs: &today, NightDurationMs: &night, TimeBands: map[string]int64{"morning": today}, Quality: "partial", timeZone: "UTC"})
	result := buildReport(history[2:], history, "live", end)
	if result.Situation["kind"] != "usage_increase" || result.Situation["observation"] != "partial" || result.Situation["comparisonDate"] != end.AddDate(0, 0, -1).Format("2006-01-02") {
		t.Fatalf("historical fallback: %+v", result.Situation)
	}
	history[0].fullDay = false
	if got := buildReport(history[2:], history, "live", end).Situation["kind"]; got != "insufficient_baseline" {
		t.Fatalf("unbounded observation: %v", got)
	}
}

func TestHistoricalPartialFallbackThroughActivityAPI(t *testing.T) {
	s, err := New(Config{DatabasePath: t.TempDir() + "/db.sqlite3", DemoCode: "secret"})
	if err != nil {
		t.Fatal(err)
	}
	defer s.Close()
	parent, childID, child := testFamily(t, s)
	day := time.Now().UTC().Truncate(24*time.Hour).AddDate(0, 0, -1)
	for i := 8; i >= 0; i-- {
		date := day.AddDate(0, 0, -i)
		duration := 1800000
		if i == 1 {
			duration = 5400000
		}
		end := date.Add(24 * time.Hour)
		if i == 0 {
			end = date.Add(15 * time.Hour)
		}
		row := map[string]any{"id": fmt.Sprint("history-", i), "localDate": date.Format("2006-01-02"), "category": "game", "durationMs": duration, "nightDurationMs": 0, "timeBands": map[string]int{"morning": duration}, "quality": "partial"}
		batch := map[string]any{"batchId": fmt.Sprint("history-batch-", i), "deviceId": "device", "source": "live", "consentVersion": "v1", "period": map[string]string{"from": date.Format(time.RFC3339), "to": end.Format(time.RFC3339), "timeZone": "UTC"}, "usage": []map[string]any{row}}
		if w := postJSON(t, s, "/v1/activity/batches", child, batch); w.Code != 200 {
			t.Fatalf("upload %d: %d %s", i, w.Code, w.Body)
		}
	}
	w := postJSON(t, s, "/v1/children/"+childID+"/reports", parent, map[string]any{"source": "live", "period": map[string]string{"from": day.AddDate(0, 0, -6).Format("2006-01-02"), "to": day.Format("2006-01-02")}})
	var result report
	if err := json.Unmarshal(w.Body.Bytes(), &result); err != nil || w.Code != 200 || result.Situation["kind"] != "usage_increase" || result.Situation["comparisonDate"] != day.AddDate(0, 0, -1).Format("2006-01-02") || result.Situation["observation"] != "partial" {
		t.Fatalf("historical report: %d %s (%v)", w.Code, w.Body, err)
	}
}
