package api

import (
	"fmt"
	"math"
	"net/http"
	"sort"
	"time"
)

type extendedTopic struct {
	key          string
	Keyword      string        `json:"keyword"`
	Category     string        `json:"category"`
	DurationMs   int64         `json:"durationMs"`
	Days         int           `json:"days"`
	EvidenceIDs  []string      `json:"evidenceIds"`
	Daily        []topicDay    `json:"daily"`
	Apps         []observedApp `json:"apps"`
	SessionCount *int64        `json:"sessionCount"`
	Score        int           `json:"score"`
}

func extendedTopicKey(row usageRow) string {
	keyword, category := reportTopic(row)
	if row.AppName != "" {
		return "app:" + row.AppKey
	}
	return category + "\x00" + keyword
}

type periodObservation struct {
	Total      int64
	Days       map[string]bool
	Complete   map[string]bool
	Zone       string
	Consistent bool
	Topics     []extendedTopic
}

func observePeriod(rows []usageRow) periodObservation {
	result := periodObservation{Days: map[string]bool{}, Complete: map[string]bool{}, Consistent: true, Topics: []extendedTopic{}}
	topics := map[string]*extendedTopic{}
	topicDays := map[string]map[string]bool{}
	topicSessions := map[string]int64{}
	sessionsKnown := true
	for _, row := range rows {
		if row.SessionCount == nil {
			sessionsKnown = false
		}
		if _, exists := result.Days[row.LocalDate]; !exists {
			result.Complete[row.LocalDate] = true
		}
		result.Days[row.LocalDate] = true
		if !row.fullDay || row.Quality != "complete" || row.DurationMs == nil {
			result.Complete[row.LocalDate] = false
		}
		if row.timeZone == "" {
			result.Consistent = false
		} else if result.Zone == "" {
			result.Zone = row.timeZone
		} else if result.Zone != row.timeZone {
			result.Consistent = false
		}
		if row.DurationMs == nil {
			continue
		}
		result.Total += *row.DurationMs
		if *row.DurationMs == 0 {
			continue
		}
		keyword, category := reportTopic(row)
		key := extendedTopicKey(row)
		if topics[key] == nil {
			topics[key] = &extendedTopic{key: key, Keyword: keyword, Category: category, EvidenceIDs: []string{}}
			topicDays[key] = map[string]bool{}
		}
		topics[key].DurationMs += *row.DurationMs
		if row.SessionCount != nil {
			topicSessions[key] += *row.SessionCount
		}
		topicDays[key][row.LocalDate] = true
		if row.ID != "" {
			topics[key].EvidenceIDs = append(topics[key].EvidenceIDs, row.ID)
		}
	}
	var maxDuration, maxSessions int64
	for key, topic := range topics {
		if topic.DurationMs > maxDuration {
			maxDuration = topic.DurationMs
		}
		if topicSessions[key] > maxSessions {
			maxSessions = topicSessions[key]
		}
	}
	scores := map[string]float64{}
	var maxScore float64
	for key, topic := range topics {
		timeScore := float64(topic.DurationMs) / float64(maxDuration)
		dayScore := float64(len(topicDays[key])) / float64(len(result.Days))
		sessionScore := float64(0)
		if maxSessions > 0 {
			sessionScore = float64(topicSessions[key]) / float64(maxSessions)
		}
		if sessionsKnown {
			scores[key] = .55*timeScore + .30*dayScore + .15*sessionScore
		} else {
			scores[key] = .65*timeScore + .35*dayScore
		}
		if scores[key] > maxScore {
			maxScore = scores[key]
		}
	}
	for key, topic := range topics {
		topic.Days = len(topicDays[key])
		topic.Score = int(math.Round(scores[key] / maxScore * 100))
		sort.Strings(topic.EvidenceIDs)
		result.Topics = append(result.Topics, *topic)
	}
	sort.Slice(result.Topics, func(i, j int) bool {
		if result.Topics[i].DurationMs == result.Topics[j].DurationMs {
			if result.Topics[i].Keyword != result.Topics[j].Keyword {
				return result.Topics[i].Keyword < result.Topics[j].Keyword
			}
			if result.Topics[i].Category != result.Topics[j].Category {
				return result.Topics[i].Category < result.Topics[j].Category
			}
			return result.Topics[i].key < result.Topics[j].key
		}
		return result.Topics[i].DurationMs > result.Topics[j].DurationMs
	})
	return result
}

func (o periodObservation) fullyObserved(days int) bool {
	if len(o.Days) != days || !o.Consistent || o.Zone == "" {
		return false
	}
	for day := range o.Days {
		if !o.Complete[day] {
			return false
		}
	}
	return true
}

type topicChange struct {
	key                  string
	Keyword              string   `json:"keyword"`
	Category             string   `json:"category"`
	CurrentDurationMs    int64    `json:"currentDurationMs"`
	PreviousDurationMs   int64    `json:"previousDurationMs"`
	DurationDifferenceMs int64    `json:"durationDifferenceMs"`
	ChangePercent        *float64 `json:"changePercent"`
}

type periodComparison struct {
	CurrentFrom          string        `json:"currentFrom"`
	CurrentTo            string        `json:"currentTo"`
	PreviousFrom         string        `json:"previousFrom"`
	PreviousTo           string        `json:"previousTo"`
	PreviousDurationMs   int64         `json:"previousDurationMs"`
	DurationDifferenceMs int64         `json:"durationDifferenceMs"`
	ChangePercent        *float64      `json:"changePercent"`
	TopicChanges         []topicChange `json:"topicChanges"`
}

func durationChangePercent(current, previous int64) *float64 {
	if previous == 0 {
		return nil
	}
	value := (float64(current) - float64(previous)) / float64(previous) * 100
	return &value
}

func completedComparisonEnd(requested time.Time, zone string, now time.Time) (time.Time, bool) {
	location, err := time.LoadLocation(zone)
	if zone == "" || err != nil {
		return time.Time{}, false
	}
	today, _ := time.Parse("2006-01-02", now.In(location).Format("2006-01-02"))
	if requested.After(today) {
		return time.Time{}, false
	}
	if requested.Equal(today) {
		return requested.AddDate(0, 0, -1), true
	}
	return requested, true
}

func comparePeriods(current, previous periodObservation, days int, previousFrom, previousTo time.Time) *periodComparison {
	if !current.fullyObserved(days) || !previous.fullyObserved(days) || current.Zone != previous.Zone {
		return nil
	}
	changes := map[string]*topicChange{}
	for _, topic := range previous.Topics {
		key := topic.key
		changes[key] = &topicChange{key: key, Keyword: topic.Keyword, Category: topic.Category, PreviousDurationMs: topic.DurationMs}
	}
	for _, topic := range current.Topics {
		key := topic.key
		if changes[key] == nil {
			changes[key] = &topicChange{key: key, Keyword: topic.Keyword, Category: topic.Category}
		}
		changes[key].CurrentDurationMs = topic.DurationMs
	}
	result := &periodComparison{PreviousFrom: previousFrom.Format("2006-01-02"), PreviousTo: previousTo.Format("2006-01-02"), PreviousDurationMs: previous.Total, DurationDifferenceMs: current.Total - previous.Total, ChangePercent: durationChangePercent(current.Total, previous.Total), TopicChanges: []topicChange{}}
	for _, change := range changes {
		change.DurationDifferenceMs = change.CurrentDurationMs - change.PreviousDurationMs
		change.ChangePercent = durationChangePercent(change.CurrentDurationMs, change.PreviousDurationMs)
		result.TopicChanges = append(result.TopicChanges, *change)
	}
	sort.Slice(result.TopicChanges, func(i, j int) bool {
		a, b := result.TopicChanges[i], result.TopicChanges[j]
		if a.Category != b.Category {
			return a.Category < b.Category
		}
		if a.Keyword != b.Keyword {
			return a.Keyword < b.Keyword
		}
		return a.key < b.key
	})
	return result
}

func (s *Server) extendedReport(w http.ResponseWriter, r *http.Request) {
	u, ok := s.role(w, r, "parent")
	if !ok {
		return
	}
	source, period := r.URL.Query().Get("source"), r.URL.Query().Get("period")
	end, err := time.Parse("2006-01-02", r.URL.Query().Get("end"))
	days := 0
	switch period {
	case "weekly":
		days = 7
	case "monthly":
		days = 30
	}
	if err != nil || days == 0 || !validSource(source) {
		writeError(w, 422, "INVALID_RANGE")
		return
	}
	tx, err := s.db.BeginTx(r.Context(), nil)
	if err != nil {
		writeError(w, 500, "INTERNAL_ERROR")
		return
	}
	defer tx.Rollback()
	if !reportSessionOK(w, r, tx, u.ID) {
		return
	}
	sub, err := readSubscription(r.Context(), tx, u.ID)
	if err != nil {
		writeError(w, 500, "INTERNAL_ERROR")
		return
	}
	if (period == "weekly" && !sub.Entitlements.WeeklyReport) || (period == "monthly" && !sub.Entitlements.MonthlyReport) {
		writeError(w, 403, "FORBIDDEN")
		return
	}
	child := r.PathValue("childID")
	allowed, err := parentOf(r.Context(), tx, u.ID, child)
	if err != nil {
		writeError(w, 500, "INTERNAL_ERROR")
		return
	}
	if !allowed {
		writeError(w, 403, "FORBIDDEN")
		return
	}
	allowed, err = consentOK(r.Context(), tx, child, "")
	if err != nil {
		writeError(w, 500, "INTERNAL_ERROR")
		return
	}
	if !allowed {
		writeError(w, 403, "CONSENT_REQUIRED")
		return
	}
	from := end.AddDate(0, 0, 1-days)
	date := func(t time.Time) string { return t.Format("2006-01-02") }
	currentRows, err := loadRows(tx, r, child, source, date(from), date(end))
	if err != nil {
		writeError(w, 500, "INTERNAL_ERROR")
		return
	}
	current := observePeriod(currentRows)
	detail := buildExtendedDetail(currentRows, from, days)
	for i := range current.Topics {
		current.Topics[i].Daily = detail.Topics[i].Daily
		current.Topics[i].Apps = detail.Topics[i].Apps
		current.Topics[i].SessionCount = detail.Topics[i].SessionCount
	}
	var comparison *periodComparison
	comparisonEnd, comparableDate := completedComparisonEnd(end, current.Zone, time.Now())
	if current.Consistent && comparableDate {
		comparisonFrom := comparisonEnd.AddDate(0, 0, 1-days)
		previousEnd := comparisonFrom.AddDate(0, 0, -1)
		previousFrom := previousEnd.AddDate(0, 0, 1-days)
		comparisonRows, loadErr := loadRows(tx, r, child, source, date(comparisonFrom), date(comparisonEnd))
		if loadErr != nil {
			writeError(w, 500, "INTERNAL_ERROR")
			return
		}
		previousRows, loadErr := loadRows(tx, r, child, source, date(previousFrom), date(previousEnd))
		if loadErr != nil {
			writeError(w, 500, "INTERNAL_ERROR")
			return
		}
		comparison = comparePeriods(observePeriod(comparisonRows), observePeriod(previousRows), days, previousFrom, previousEnd)
		if comparison != nil {
			comparison.CurrentFrom, comparison.CurrentTo = date(comparisonFrom), date(comparisonEnd)
		}
	}
	quality := "partial"
	if current.fullyObserved(days) {
		quality = "complete"
	}
	if len(current.Days) == 0 {
		quality = "unavailable"
	}
	recommendations := []map[string]any{}
	for i, topic := range current.Topics {
		if i == 3 {
			break
		}
		recommendations = append(recommendations,
			map[string]any{"kind": "conversation", "message": fmt.Sprintf("%s 이용 기록을 함께 살펴보고 어떤 점이 재미있는지 물어보세요.", topic.Keyword), "evidenceIds": topic.EvidenceIDs},
			map[string]any{"kind": "activity", "message": fmt.Sprintf("%s에 관해 궁금한 것을 그림이나 글로 함께 표현해 보세요.", topic.Keyword), "evidenceIds": topic.EvidenceIDs},
			map[string]any{"kind": "explore", "message": fmt.Sprintf("%s와 관련해 더 알아보고 싶은 주제를 함께 골라보세요.", topic.Keyword), "evidenceIds": topic.EvidenceIDs},
		)
	}
	writeJSON(w, 200, map[string]any{"recommendations": recommendations, "recommendationMode": "rule_based", "source": source, "kind": period, "period": map[string]string{"from": date(from), "to": date(end)}, "coverage": map[string]any{"observedDays": len(current.Days), "expectedDays": days, "quality": quality}, "observedDurationMs": current.Total, "days": detail.Days, "categories": detail.Categories, "weeklyBuckets": detail.WeeklyBuckets, "topics": current.Topics, "comparison": comparison, "limits": []string{"앱 이용 통계만으로 앱 안의 콘텐츠나 자녀의 감정을 알 수 없습니다.", "기록이 없는 날짜를 사용 시간이 0인 날짜로 취급하지 않습니다."}})
}
