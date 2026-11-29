package api

import (
	"testing"
	"time"
)

func TestExtendedDetailDistinguishesMissingAndObservedZero(t *testing.T) {
	from := time.Date(2026, 11, 1, 0, 0, 0, 0, time.UTC)
	positive, zero, sessions := int64(1000), int64(0), int64(2)
	rows := []usageRow{
		{ID: "one", LocalDate: "2026-11-01", AppKey: "Minecraft", AppName: "Minecraft", Category: "game", DurationMs: &positive, SessionCount: &sessions, Quality: "partial"},
		{ID: "two", LocalDate: "2026-11-02", Category: "education", DurationMs: &zero, Quality: "complete"},
	}
	detail := buildExtendedDetail(rows, from, 7)
	if len(detail.Days) != 7 || detail.Days[0].DurationMs == nil || *detail.Days[0].DurationMs != 1000 || detail.Days[1].DurationMs == nil || *detail.Days[1].DurationMs != 0 || detail.Days[2].DurationMs != nil {
		t.Fatalf("daily values: %+v", detail.Days)
	}
	if len(detail.Topics) != 1 || len(detail.Topics[0].Daily) != 7 || detail.Topics[0].Daily[1].State != "topic_unobserved" || detail.Topics[0].Daily[2].State != "unobserved" || detail.Topics[0].Daily[1].DurationMs != nil {
		t.Fatalf("topic days: %+v", detail.Topics)
	}
	if detail.Topics[0].SessionCount == nil || *detail.Topics[0].SessionCount != 2 || len(detail.Topics[0].Apps) != 1 {
		t.Fatalf("topic details: %+v", detail.Topics[0])
	}
}

func TestExtendedDetailUnknownSessionsAndPrivateAppName(t *testing.T) {
	from := time.Date(2026, 11, 1, 0, 0, 0, 0, time.UTC)
	duration, sessions := int64(1000), int64(2)
	rows := []usageRow{
		{ID: "one", LocalDate: "2026-11-01", AppKey: "private.package", Category: "game", DurationMs: &duration, SessionCount: &sessions},
		{ID: "two", LocalDate: "2026-11-02", AppKey: "another.private.package", Category: "game", DurationMs: &duration},
	}
	detail := buildExtendedDetail(rows, from, 7)
	if len(detail.Topics) != 1 || detail.Topics[0].SessionCount != nil || len(detail.Topics[0].Apps) != 0 {
		t.Fatalf("unknown sessions or public apps: %+v", detail.Topics)
	}
}

func TestExtendedDetailMonthlyBucketsCoverWholePeriod(t *testing.T) {
	from := time.Date(2026, 11, 1, 0, 0, 0, 0, time.UTC)
	duration := int64(1000)
	detail := buildExtendedDetail([]usageRow{{ID: "one", LocalDate: "2026-11-30", Category: "game", DurationMs: &duration}}, from, 30)
	if len(detail.WeeklyBuckets) != 5 || detail.WeeklyBuckets[4].From != "2026-11-29" || detail.WeeklyBuckets[4].To != "2026-11-30" || detail.WeeklyBuckets[4].ObservedDays != 1 || detail.WeeklyBuckets[4].DurationMs == nil || *detail.WeeklyBuckets[4].DurationMs != 1000 {
		t.Fatalf("buckets: %+v", detail.WeeklyBuckets)
	}
	if detail.WeeklyBuckets[0].DurationMs != nil {
		t.Fatalf("empty bucket must not be zero: %+v", detail.WeeklyBuckets[0])
	}
}

func TestComparisonEndsBeforeUnfinishedLocalDay(t *testing.T) {
	now := time.Date(2026, 11, 29, 0, 30, 0, 0, time.UTC)
	requested := time.Date(2026, 11, 29, 0, 0, 0, 0, time.UTC)
	end, ok := completedComparisonEnd(requested, "Asia/Seoul", now)
	if !ok || end.Format("2006-01-02") != "2026-11-28" {
		t.Fatalf("today: %v %v", end, ok)
	}
	historical := requested.AddDate(0, 0, -2)
	end, ok = completedComparisonEnd(historical, "Asia/Seoul", now)
	if !ok || !end.Equal(historical) {
		t.Fatalf("historical: %v %v", end, ok)
	}
	if _, ok = completedComparisonEnd(requested, "", now); ok {
		t.Fatal("unknown timezone accepted")
	}
}
