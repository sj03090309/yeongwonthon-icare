package api

import (
	"encoding/json"
	"math"
	"testing"
	"time"
)

func TestExtendedScoresMatchBasicReportWithAndWithoutSessions(t *testing.T) {
	d1, d2, s1, s2 := int64(2000), int64(1000), int64(1), int64(10)
	rows := []usageRow{
		{ID: "a", LocalDate: "2026-11-01", Category: "game", DurationMs: &d1, SessionCount: &s1},
		{ID: "b", LocalDate: "2026-11-02", Category: "education", DurationMs: &d2, SessionCount: &s2},
	}
	for _, missing := range []bool{false, true} {
		if missing {
			rows[0].SessionCount = nil
		}
		want := buildReportForDay(rows, nil, "live", time.Date(2026, 11, 2, 0, 0, 0, 0, time.UTC), true)
		actual := observePeriod(rows)
		for _, interest := range want.Interests {
			found := false
			for _, topic := range actual.Topics {
				if topic.Keyword == interest.Keyword {
					found = true
					if topic.Score != interest.Score {
						t.Fatalf("missing=%v %s got %d want %d", missing, topic.Keyword, topic.Score, interest.Score)
					}
				}
			}
			if !found {
				t.Fatalf("missing topic %s", interest.Keyword)
			}
		}
	}
}

func TestExtendedComparisonChangePercent(t *testing.T) {
	date := time.Date(2026, 11, 1, 0, 0, 0, 0, time.UTC)
	d1, d2, zero := int64(1500), int64(1000), int64(0)
	row := func(duration *int64) usageRow {
		return usageRow{LocalDate: "2026-11-01", Category: "game", DurationMs: duration, Quality: "complete", fullDay: true, timeZone: "UTC"}
	}
	comparison := comparePeriods(observePeriod([]usageRow{row(&d1)}), observePeriod([]usageRow{row(&d2)}), 1, date, date)
	if comparison == nil || comparison.ChangePercent == nil || math.Abs(*comparison.ChangePercent-50) > 0.001 || comparison.TopicChanges[0].ChangePercent == nil || *comparison.TopicChanges[0].ChangePercent != 50 {
		t.Fatalf("comparison: %+v", comparison)
	}
	comparison = comparePeriods(observePeriod([]usageRow{row(&d1)}), observePeriod([]usageRow{row(&zero)}), 1, date, date)
	if comparison == nil || comparison.ChangePercent != nil || comparison.TopicChanges[0].ChangePercent != nil {
		t.Fatalf("zero baseline: %+v", comparison)
	}
	data, err := json.Marshal(comparison)
	if err != nil || !json.Valid(data) {
		t.Fatalf("invalid json %s: %v", data, err)
	}
	partial := row(&d1)
	partial.Quality = "partial"
	if comparePeriods(observePeriod([]usageRow{partial}), observePeriod([]usageRow{row(&d2)}), 1, date, date) != nil {
		t.Fatal("partial comparison allowed")
	}
}

func TestExtendedSameNameTopicOrderingIsDeterministic(t *testing.T) {
	duration := int64(1000)
	rows := []usageRow{
		{ID: "a", LocalDate: "2026-11-01", AppKey: "app.a", AppName: "Same", Category: "game", DurationMs: &duration},
		{ID: "b", LocalDate: "2026-11-02", AppKey: "app.b", AppName: "Same", Category: "education", DurationMs: &duration},
		{ID: "c", LocalDate: "2026-11-03", AppKey: "app.c", AppName: "Same", Category: "game", DurationMs: &duration},
	}
	want := observePeriod(rows).Topics
	detail := buildExtendedDetail(rows, time.Date(2026, 11, 1, 0, 0, 0, 0, time.UTC), 7)
	for i, topic := range want {
		for j, row := range rows {
			if (detail.Topics[i].Daily[j].State == "observed") != (topic.key == extendedTopicKey(row)) {
				t.Fatalf("topic %s has another app's daily value: %+v", topic.key, detail.Topics[i].Daily)
			}
		}
	}
	for i := 0; i < 100; i++ {
		got := observePeriod(rows).Topics
		for j := range want {
			if got[j].key != want[j].key {
				t.Fatalf("unstable order: %+v vs %+v", got, want)
			}
		}
	}
}
