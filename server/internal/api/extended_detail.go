package api

import (
	"sort"
	"time"
)

type observedDay struct {
	Date       string `json:"date"`
	State      string `json:"state"`
	DurationMs *int64 `json:"durationMs"`
	Quality    string `json:"quality"`
}

type topicDay struct {
	Date       string `json:"date"`
	State      string `json:"state"`
	DurationMs *int64 `json:"durationMs"`
}

type categoryDuration struct {
	Category   string `json:"category"`
	DurationMs int64  `json:"durationMs"`
}

type observedApp struct {
	Name       string `json:"name"`
	DurationMs int64  `json:"durationMs"`
}

type detailTopic struct {
	Daily        []topicDay    `json:"daily"`
	Apps         []observedApp `json:"apps"`
	SessionCount *int64        `json:"sessionCount"`
}

type observationBucket struct {
	From         string             `json:"from"`
	To           string             `json:"to"`
	ObservedDays int                `json:"observedDays"`
	DurationMs   *int64             `json:"durationMs"`
	Categories   []categoryDuration `json:"categories"`
}

type extendedDetail struct {
	Days          []observedDay
	Categories    []categoryDuration
	Topics        []detailTopic
	WeeklyBuckets []observationBucket
}

func sortedCategories(values map[string]int64) []categoryDuration {
	out := make([]categoryDuration, 0, len(values))
	for name, duration := range values {
		out = append(out, categoryDuration{Category: name, DurationMs: duration})
	}
	sort.Slice(out, func(i, j int) bool { return out[i].Category < out[j].Category })
	return out
}

func buildExtendedDetail(rows []usageRow, from time.Time, days int) extendedDetail {
	date := func(t time.Time) string { return t.Format("2006-01-02") }
	observation := observePeriod(rows)
	byDay := map[string][]usageRow{}
	categoryTotals := map[string]int64{}
	for _, row := range rows {
		byDay[row.LocalDate] = append(byDay[row.LocalDate], row)
		if row.DurationMs != nil {
			_, category := publicTopic(row)
			categoryTotals[category] += *row.DurationMs
		}
	}
	result := extendedDetail{Days: []observedDay{}, Categories: sortedCategories(categoryTotals), Topics: []detailTopic{}, WeeklyBuckets: []observationBucket{}}
	for i := 0; i < days; i++ {
		day := date(from.AddDate(0, 0, i))
		entry := observedDay{Date: day, State: "unobserved", Quality: "unavailable"}
		if dayRows := byDay[day]; len(dayRows) > 0 {
			entry.State, entry.Quality = "observed", "complete"
			for _, row := range dayRows {
				if !row.fullDay || row.Quality != "complete" || row.DurationMs == nil {
					entry.Quality = "partial"
				}
				if row.DurationMs != nil {
					if entry.DurationMs == nil {
						entry.DurationMs = new(int64)
					}
					*entry.DurationMs += *row.DurationMs
				}
			}
		}
		result.Days = append(result.Days, entry)
	}
	for _, topic := range observation.Topics {
		topicResult := detailTopic{Daily: []topicDay{}, Apps: []observedApp{}}
		known := true
		var sessions int64
		for _, day := range result.Days {
			entry := topicDay{Date: day.Date, State: "unobserved"}
			if day.State == "observed" {
				entry.State = "topic_unobserved"
			}
			for _, row := range byDay[day.Date] {
				keyword, category := reportTopic(row)
				if keyword != topic.Keyword || category != topic.Category {
					continue
				}
				if row.SessionCount == nil {
					known = false
				} else {
					sessions += *row.SessionCount
				}
				if row.DurationMs != nil {
					entry.State = "observed"
					if entry.DurationMs == nil {
						entry.DurationMs = new(int64)
					}
					*entry.DurationMs += *row.DurationMs
				}
			}
			topicResult.Daily = append(topicResult.Daily, entry)
		}
		if known {
			topicResult.SessionCount = &sessions
		}
		if topic.Keyword != topic.Category {
			topicResult.Apps = append(topicResult.Apps, observedApp{Name: topic.Keyword, DurationMs: topic.DurationMs})
		}
		result.Topics = append(result.Topics, topicResult)
	}
	if days == 30 {
		for start := 0; start < days; start += 7 {
			end := min(start+7, days)
			bucket := observationBucket{From: result.Days[start].Date, To: result.Days[end-1].Date}
			categories := map[string]int64{}
			for _, day := range result.Days[start:end] {
				if day.State == "observed" {
					bucket.ObservedDays++
				}
				if day.DurationMs != nil {
					if bucket.DurationMs == nil {
						bucket.DurationMs = new(int64)
					}
					*bucket.DurationMs += *day.DurationMs
				}
				for _, row := range byDay[day.Date] {
					if row.DurationMs != nil {
						_, category := publicTopic(row)
						categories[category] += *row.DurationMs
					}
				}
			}
			bucket.Categories = sortedCategories(categories)
			result.WeeklyBuckets = append(result.WeeklyBuckets, bucket)
		}
	}
	return result
}
