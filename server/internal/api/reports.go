package api

import (
	"database/sql"
	"encoding/json"
	"fmt"
	"math"
	"net/http"
	"sort"
	"strings"
	"time"
)

type reportRequest struct {
	Source string `json:"source"`
	Period struct {
		From string `json:"from"`
		To   string `json:"to"`
	} `json:"period"`
}

type reportInterest struct {
	Keyword     string   `json:"keyword"`
	Category    string   `json:"category"`
	Score       int      `json:"score"`
	Confidence  string   `json:"confidence"`
	EvidenceIDs []string `json:"evidenceIds"`
	Description string   `json:"description"`
}

type report struct {
	Status          string            `json:"status"`
	Source          string            `json:"source"`
	GeneratedAt     string            `json:"generatedAt"`
	AnalysisMode    string            `json:"analysisMode"`
	ModelStatus     string            `json:"modelStatus"`
	Coverage        map[string]any    `json:"coverage"`
	Interests       []reportInterest  `json:"interests"`
	Situation       map[string]any    `json:"situation"`
	Actions         []any             `json:"actions"`
	RelatedTopics   []string          `json:"relatedTopics"`
	Limits          []string          `json:"limits"`
	Stale           bool              `json:"stale,omitempty"`
	Period          map[string]string `json:"period"`
	RefreshStatus   string            `json:"refreshStatus,omitempty"`
	modelComparison *ModelComparison
}

func loadRows(tx *sql.Tx, r *http.Request, child, source, from, to string) ([]usageRow, error) {
	rows, err := tx.QueryContext(r.Context(), "SELECT data FROM usage_daily WHERE child_id=? AND source=? AND local_date BETWEEN ? AND ? ORDER BY local_date,app_key", child, source, from, to)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	result := []usageRow{}
	for rows.Next() {
		var data string
		var stored storedUsage
		if err = rows.Scan(&data); err != nil {
			return nil, err
		}
		if err = json.Unmarshal([]byte(data), &stored); err != nil {
			return nil, err
		}
		stored.usageRow.fullDay = stored.FullDay
		stored.usageRow.timeZone = stored.TimeZone
		result = append(result, stored.usageRow)
	}
	return result, rows.Err()
}

func reportInputs(rows []usageRow) []storedUsage {
	result := make([]storedUsage, 0, len(rows))
	for _, row := range rows {
		result = append(result, storedUsage{usageRow: row, FullDay: row.fullDay, TimeZone: row.timeZone})
	}
	return result
}

func buildReport(rows, history []usageRow, source string, end time.Time) report {
	return buildReportForDay(rows, history, source, end, false)
}

func buildReportForDay(rows, history []usageRow, source string, end time.Time, historical bool) report {
	type group struct {
		key, category   string
		total, sessions int64
		days            map[string]bool
		evidence        []string
		score           float64
		specific        bool
	}
	groups := map[string]*group{}
	days := map[string]bool{}
	sessionsKnown := true
	for _, row := range rows {
		days[row.LocalDate] = true
		if row.SessionCount == nil {
			sessionsKnown = false
		}
		if row.DurationMs == nil || *row.DurationMs == 0 {
			continue
		}
		topic, category := reportTopic(row)
		key := topic
		if row.AppName != "" {
			key = "app:" + row.AppKey
		}
		g := groups[key]
		if g == nil {
			g = &group{key: topic, category: category, days: map[string]bool{}, specific: topic != category}
			groups[key] = g
		}
		g.total += *row.DurationMs
		if row.SessionCount != nil {
			g.sessions += *row.SessionCount
		}
		g.days[row.LocalDate] = true
		g.evidence = append(g.evidence, row.ID)
	}
	var maxTime, maxSessions int64
	for _, g := range groups {
		if g.total > maxTime {
			maxTime = g.total
		}
		if g.sessions > maxSessions {
			maxSessions = g.sessions
		}
	}
	var maxScore float64
	for _, g := range groups {
		t := float64(g.total) / float64(maxTime)
		d := float64(len(g.days)) / float64(len(days))
		n := float64(0)
		if maxSessions > 0 {
			n = float64(g.sessions) / float64(maxSessions)
		}
		if sessionsKnown {
			g.score = .55*t + .30*d + .15*n
		} else {
			g.score = .65*t + .35*d
		}
		if g.score > maxScore {
			maxScore = g.score
		}
	}
	ordered := make([]*group, 0, len(groups))
	for _, g := range groups {
		ordered = append(ordered, g)
	}
	sort.Slice(ordered, func(i, j int) bool {
		if ordered[i].score == ordered[j].score {
			return ordered[i].key < ordered[j].key
		}
		return ordered[i].score > ordered[j].score
	})
	interests := []reportInterest{}
	for i, g := range ordered {
		if i == 5 {
			break
		}
		interests = append(interests, reportInterest{Keyword: g.key, Category: g.category, Score: int(math.Round(g.score / maxScore * 100)), Confidence: interestConfidence(len(g.days), g.specific), EvidenceIDs: g.evidence, Description: "해당 앱 또는 분류의 이용 시간이 관측되었습니다."})
	}
	status := "ready"
	actions := []any{}
	if len(groups) == 0 {
		status = "insufficient"
	} else {
		actions = append(actions, map[string]any{"kind": "conversation", "title": fmt.Sprintf("최근 이용한 %s에 대해 편하게 물어보세요.", interests[0].Keyword), "evidenceIds": interests[0].EvidenceIDs})
	}
	kind := "insufficient_baseline"
	firstComparisonDay := end.AddDate(0, 0, -7).Format("2006-01-02")
	lastComparisonDay := end.Format("2006-01-02")
	comparisonReady := true
	partialComparison := false
	comparisonDays := map[string]bool{}
	cutoff, timeZone := "", ""
	baselineZone := ""
	consistentZone := true
	for _, row := range history {
		if row.LocalDate < firstComparisonDay || row.LocalDate > lastComparisonDay {
			continue
		}
		if row.timeZone == "" {
			consistentZone = false
		} else if baselineZone == "" {
			baselineZone = row.timeZone
		} else if row.timeZone != baselineZone {
			consistentZone = false
		}
		c := row.Comparison
		if row.Quality != "complete" {
			partialComparison = true
		}
		if (row.Quality != "complete" && row.Quality != "partial" && row.Quality != "estimated") || c == nil || c.DurationMs == nil || c.NightDurationMs == nil || c.TimeBands == nil || row.timeZone == "" {
			comparisonReady = false
			continue
		}
		if cutoff == "" {
			cutoff, timeZone = c.Until, row.timeZone
		}
		if c.Until != cutoff || row.timeZone != timeZone {
			comparisonReady = false
		}
		comparisonDays[row.LocalDate] = true
	}
	for i := 0; i <= 7; i++ {
		if !comparisonDays[end.AddDate(0, 0, -i).Format("2006-01-02")] {
			comparisonReady = false
		}
	}
	// A baseline is considered complete only if all seven previous dates have explicitly complete observations.
	complete := map[string]bool{}
	total := map[string]int64{}
	night := map[string]int64{}
	bands := map[string]map[string]int64{}
	incomplete := map[string]bool{}
	for _, row := range history {
		duration, nightDuration, timeBands := row.DurationMs, row.NightDurationMs, row.TimeBands
		if comparisonReady && row.LocalDate >= firstComparisonDay && row.LocalDate <= lastComparisonDay {
			duration, nightDuration, timeBands = row.Comparison.DurationMs, row.Comparison.NightDurationMs, row.Comparison.TimeBands
		}
		if (!row.fullDay && !comparisonReady) || (!comparisonReady && row.Quality != "complete" && !(historical && (row.Quality == "partial" || row.Quality == "estimated"))) || nightDuration == nil || timeBands == nil {
			incomplete[row.LocalDate] = true
		}
		complete[row.LocalDate] = true
		if duration != nil {
			total[row.LocalDate] += *duration
		}
		if nightDuration != nil {
			night[row.LocalDate] += *nightDuration
		}
		if bands[row.LocalDate] == nil {
			bands[row.LocalDate] = map[string]int64{}
		}
		for k, v := range timeBands {
			bands[row.LocalDate][k] += v
		}
	}
	baseline := true
	var totalSum, nightSum int64
	bandSum := map[string]int64{}
	for i := 1; i <= 7; i++ {
		day := end.AddDate(0, 0, -i).Format("2006-01-02")
		if !complete[day] || incomplete[day] {
			baseline = false
		}
		totalSum += total[day]
		nightSum += night[day]
		for k, v := range bands[day] {
			bandSum[k] += v
		}
	}
	today := end.Format("2006-01-02")
	situationEvidence := []string{}
	var modelComparison *ModelComparison
	if baseline && complete[today] && !incomplete[today] && consistentZone {
		firstDay := end.AddDate(0, 0, -7).Format("2006-01-02")
		seenEvidence := map[string]bool{}
		for _, row := range history {
			if row.LocalDate >= firstDay && row.LocalDate <= today && row.ID != "" && !seenEvidence[row.ID] {
				situationEvidence = append(situationEvidence, row.ID)
				seenEvidence[row.ID] = true
			}
		}
		sort.Strings(situationEvidence)
		nowTotal, baseTotal := float64(total[today]), float64(totalSum)/7
		nowNight, baseNight := float64(night[today]), float64(nightSum)/7
		basis := "full_day"
		if comparisonReady {
			basis = "same_time"
		}
		modelComparison = &ModelComparison{Basis: basis, CurrentDurationMs: total[today], BaselineDurationMs: baseTotal, CurrentNightMs: night[today], BaselineNightMs: baseNight}
		switch {
		case nowNight >= 2*baseNight && nowNight-baseNight >= 1800000:
			kind = "night_increase"
		case nowTotal >= 1.5*baseTotal && nowTotal-baseTotal >= 2700000:
			kind = "usage_increase"
		case nowTotal <= .5*baseTotal && baseTotal-nowTotal >= 2700000:
			kind = "usage_decrease"
		default:
			kind = "stable"
			if nowTotal > 0 && baseTotal > 0 {
				allBands := map[string]bool{}
				for k := range bands[today] {
					allBands[k] = true
				}
				for k := range bandSum {
					allBands[k] = true
				}
				for k := range allBands {
					if math.Abs(float64(bands[today][k])/nowTotal-(float64(bandSum[k])/7)/baseTotal) >= .30 {
						kind = "routine_shift"
						break
					}
				}
			}
		}
	}
	if kind == "insufficient_baseline" && !historical {
		previous := end.AddDate(0, 0, -1)
		fallback := buildReportForDay(rows, history, source, previous, true)
		if fallback.Situation["kind"] != "insufficient_baseline" {
			return fallback
		}
	}
	message := situationMessage(kind)
	observation := "unavailable"
	if kind != "insufficient_baseline" {
		observation = "complete"
	}
	if (comparisonReady || historical) && partialComparison && kind != "insufficient_baseline" {
		observation = "partial"
		if historical {
			message = "어제까지 기록된 부분 관측을 하루 단위로 비교했어요. 실제 변화와 다를 수 있어요. " + message
		} else {
			message = "부분 관측된 기록의 같은 시간대 비교입니다. 실제 변화와 다를 수 있어요. " + message
		}
	}
	return report{Status: status, Source: source, GeneratedAt: time.Now().UTC().Format(time.RFC3339Nano), AnalysisMode: "rule_based", ModelStatus: "unavailable", Coverage: map[string]any{"days": len(days), "quality": "limited"}, Interests: interests, Situation: map[string]any{"kind": kind, "icon": "neutral", "evidenceIds": situationEvidence, "message": message, "observation": observation, "comparisonDate": today}, Actions: actions, RelatedTopics: []string{}, Limits: []string{"앱 이용 통계만으로 실제 활동이나 감정을 확정할 수 없습니다.", "변화 분석은 관측 범위와 품질에 영향을 받습니다."}, modelComparison: modelComparison}
}

func situationMessage(kind string) string {
	switch kind {
	case "night_increase":
		return "이전 기준 기간보다 야간 이용시간이 늘었어요."
	case "usage_increase":
		return "이전 기준 기간보다 전체 이용시간이 늘었어요."
	case "usage_decrease":
		return "이전 기준 기간보다 전체 이용시간이 줄었어요."
	case "routine_shift":
		return "이전 기준 기간과 비교해 주로 이용한 시간대가 달라졌어요."
	case "stable":
		return "이전 기준 기간과 비교해 이용 패턴에 큰 변화가 없어요."
	default:
		return "변화 분석에 필요한 충분한 기준 기간이 없습니다."
	}
}

func interestConfidence(days int, specific bool) string {
	if !specific || days < 3 {
		return "low"
	}
	if days >= 7 {
		return "high"
	}
	return "medium"
}

func (s *Server) createReport(w http.ResponseWriter, r *http.Request) {
	u, ok := s.role(w, r, "parent")
	if !ok {
		return
	}
	var body reportRequest
	if !decode(w, r, &body) {
		return
	}
	start, e1 := time.Parse("2006-01-02", body.Period.From)
	end, e2 := time.Parse("2006-01-02", body.Period.To)
	if !validSource(body.Source) || e1 != nil || e2 != nil || start.After(end) || end.Sub(start) >= 7*24*time.Hour {
		writeError(w, 422, "INVALID_RANGE")
		return
	}
	obs := &operationResponse{ResponseWriter: w}
	s.generateReport(obs, r, u, body, end)
	if obs.status >= http.StatusInternalServerError && r.Context().Err() == nil {
		s.recordOperation("report", body.Source, "error", obs.code, obs.requestID)
	}
}

func (s *Server) generateReport(w http.ResponseWriter, r *http.Request, u user, body reportRequest, end time.Time) {
	select {
	case s.reportGate <- struct{}{}:
		defer func() { <-s.reportGate }()
	case <-r.Context().Done():
		writeError(w, 503, "SERVICE_UNAVAILABLE")
		return
	}
	tx, err := s.db.BeginTx(r.Context(), nil)
	if err != nil {
		writeError(w, 500, "INTERNAL_ERROR")
		return
	}
	defer tx.Rollback()
	child := r.PathValue("childID")
	if !reportSessionOK(w, r, tx, u.ID) {
		return
	}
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
	// A newer upload may have replaced this queued job before it acquired the
	// report gate. Skip it before reserving or calling the model.
	if expected, ok := r.Context().Value(reportJobKey{}).(string); ok {
		var currentJob string
		err = tx.QueryRowContext(r.Context(), "SELECT job_id FROM report_jobs WHERE child_id=? AND source=?", child, body.Source).Scan(&currentJob)
		if err == sql.ErrNoRows || (err == nil && currentJob != expected) {
			writeJSON(w, 200, map[string]string{"status": "superseded"})
			return
		}
		if err != nil {
			writeError(w, 500, "INTERNAL_ERROR")
			return
		}
	}
	rows, err := loadRows(tx, r, child, body.Source, body.Period.From, body.Period.To)
	if err != nil {
		writeError(w, 500, "INTERNAL_ERROR")
		return
	}
	history, err := loadRows(tx, r, child, body.Source, end.AddDate(0, 0, -8).Format("2006-01-02"), body.Period.To)
	if err != nil {
		writeError(w, 500, "INTERNAL_ERROR")
		return
	}
	input, _ := json.Marshal([]any{s.config.ModelName, s.config.Analyzer != nil, body, reportInputs(rows), reportInputs(history)})
	inputHash := hashed(string(input))
	var oldHash, oldJSON string
	var stale bool
	err = tx.QueryRowContext(r.Context(), "SELECT input_hash,report_json,stale FROM reports WHERE child_id=? AND source=?", child, body.Source).Scan(&oldHash, &oldJSON, &stale)
	if err != nil && err != sql.ErrNoRows {
		writeError(w, 500, "INTERNAL_ERROR")
		return
	}
	if err == nil && oldHash == inputHash && !stale {
		var cached report
		if json.Unmarshal([]byte(oldJSON), &cached) == nil && cached.ModelStatus != "error" && cached.ModelStatus != "rate_limited" {
			writeJSON(w, 200, cached)
			return
		}
	}
	result := buildReport(rows, history, body.Source, end)
	result.Period = map[string]string{"from": body.Period.From, "to": body.Period.To}
	codex, _ := s.config.Analyzer.(*CodexAnalyzer)
	hasInterests := len(result.Interests) > 0
	callModel := false
	if hasInterests && codex != nil {
		ready, coolingDown := codex.questionState()
		// A warm bank needs neither an external call nor a family quota slot.
		callModel = ready
		if coolingDown {
			result.ModelStatus = "error"
		}
	}
	if hasInterests && s.config.Analyzer != nil && !callModel && result.ModelStatus != "error" {
		var family string
		err = tx.QueryRowContext(r.Context(), "SELECT family_id FROM family_members WHERE user_id=?", child).Scan(&family)
		if err != nil {
			writeError(w, 500, "INTERNAL_ERROR")
			return
		}
		var count int
		startOfDay := time.Now().UTC().Truncate(24 * time.Hour).Format(time.RFC3339Nano)
		if err = tx.QueryRowContext(r.Context(), "SELECT count(*) FROM model_calls WHERE family_id=? AND called_at>=?", family, startOfDay).Scan(&count); err != nil {
			writeError(w, 500, "INTERNAL_ERROR")
			return
		}
		if count < 4 {
			if _, err = tx.ExecContext(r.Context(), "INSERT INTO model_calls VALUES(?,?)", family, time.Now().UTC().Format(time.RFC3339Nano)); err != nil {
				writeError(w, 500, "INTERNAL_ERROR")
				return
			}
			callModel = true
		} else {
			result.ModelStatus = "rate_limited"
		}
	}
	if err = tx.Commit(); err != nil {
		writeError(w, 500, "INTERNAL_ERROR")
		return
	}
	if callModel {
		modelData := modelInput(rows, end, result.Situation["kind"].(string), result.modelComparison)
		modelData.primaryTopic = result.Interests[0].Category
		output, modelErr := s.config.Analyzer.Analyze(r.Context(), modelData)
		if modelErr == nil {
			result, modelErr = enrichReport(result, rows, output)
		}
		if modelErr != nil {
			result.ModelStatus = "error"
		}
	}
	// Never hold a database transaction while calling an external service. Recheck
	// authorization, consent and input after the call before storing its result.
	tx, err = s.db.BeginTx(r.Context(), nil)
	if err != nil {
		writeError(w, 500, "INTERNAL_ERROR")
		return
	}
	defer tx.Rollback()
	if !reportSessionOK(w, r, tx, u.ID) {
		return
	}
	allowed, err = parentOf(r.Context(), tx, u.ID, child)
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
	current, err := loadRows(tx, r, child, body.Source, body.Period.From, body.Period.To)
	if err != nil {
		writeError(w, 500, "INTERNAL_ERROR")
		return
	}
	currentHistory, err := loadRows(tx, r, child, body.Source, end.AddDate(0, 0, -7).Format("2006-01-02"), body.Period.To)
	if err != nil {
		writeError(w, 500, "INTERNAL_ERROR")
		return
	}
	currentInput, _ := json.Marshal([]any{s.config.ModelName, s.config.Analyzer != nil, body, reportInputs(current), reportInputs(currentHistory)})
	if hashed(string(currentInput)) != inputHash {
		result.Stale = true
		writeJSON(w, 200, result)
		return
	}
	if expected, ok := r.Context().Value(reportJobKey{}).(string); ok {
		var currentJob string
		if err = tx.QueryRowContext(r.Context(), "SELECT job_id FROM report_jobs WHERE child_id=? AND source=?", child, body.Source).Scan(&currentJob); err != nil || currentJob != expected {
			result.Stale = true
			writeJSON(w, 200, result)
			return
		}
	}
	if (result.ModelStatus == "error" || result.ModelStatus == "rate_limited") && oldJSON != "" {
		var old report
		if json.Unmarshal([]byte(oldJSON), &old) == nil && old.Status == "ready" && old.Period["from"] == body.Period.From && old.Period["to"] == body.Period.To {
			old.Stale = true
			old.ModelStatus = result.ModelStatus
			encoded, _ := json.Marshal(old)
			if _, err = tx.ExecContext(r.Context(), "UPDATE reports SET report_json=?,stale=1 WHERE child_id=? AND source=?", string(encoded), child, body.Source); err != nil {
				writeError(w, 500, "INTERNAL_ERROR")
				return
			}
			if err = tx.Commit(); err != nil {
				writeError(w, 500, "INTERNAL_ERROR")
				return
			}
			writeJSON(w, 200, old)
			return
		}
	}
	encoded, err := json.Marshal(result)
	if err != nil {
		writeError(w, 500, "INTERNAL_ERROR")
		return
	}
	_, err = tx.ExecContext(r.Context(), `INSERT INTO reports VALUES(?,?,?,?,0) ON CONFLICT(child_id,source) DO UPDATE SET input_hash=excluded.input_hash,report_json=excluded.report_json,stale=0`, child, body.Source, inputHash, string(encoded))
	if err != nil || tx.Commit() != nil {
		writeError(w, 500, "INTERNAL_ERROR")
		return
	}
	writeJSON(w, 200, result)
}

func reportSessionOK(w http.ResponseWriter, r *http.Request, tx *sql.Tx, parent string) bool {
	if _, job := r.Context().Value(reportJobKey{}).(string); job {
		return true
	}
	scheme, token, found := strings.Cut(r.Header.Get("Authorization"), " ")
	if !found || !strings.EqualFold(scheme, "Bearer") || token == "" {
		writeError(w, 401, "UNAUTHENTICATED")
		return false
	}
	var expires string
	err := tx.QueryRowContext(r.Context(), `SELECT s.expires_at FROM sessions s JOIN users u ON u.id=s.user_id LEFT JOIN member_state m ON m.user_id=u.id WHERE s.token_hash=? AND s.user_id=? AND s.revoked_at IS NULL AND COALESCE(m.status,'active')='active'`, hashed(token), parent).Scan(&expires)
	if err != nil && err != sql.ErrNoRows {
		writeError(w, 500, "INTERNAL_ERROR")
		return false
	}
	deadline, parseErr := time.Parse(time.RFC3339Nano, expires)
	if err == sql.ErrNoRows || parseErr != nil || !deadline.After(time.Now()) {
		writeError(w, 401, "UNAUTHENTICATED")
		return false
	}
	return true
}

func (s *Server) latestReport(w http.ResponseWriter, r *http.Request) {
	u, ok := s.role(w, r, "parent")
	if !ok {
		return
	}
	source := r.URL.Query().Get("source")
	if source == "" {
		source = "live"
	}
	if !validSource(source) {
		writeError(w, 422, "INVALID_REQUEST")
		return
	}
	tx, err := s.db.BeginTx(r.Context(), nil)
	if err != nil {
		writeError(w, 500, "INTERNAL_ERROR")
		return
	}
	defer tx.Rollback()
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
	var data string
	var stale bool
	jobStatus := ""
	jobErr := tx.QueryRowContext(r.Context(), "SELECT status FROM report_jobs WHERE child_id=? AND source=?", child, source).Scan(&jobStatus)
	if jobErr != nil && jobErr != sql.ErrNoRows {
		writeError(w, 500, "INTERNAL_ERROR")
		return
	}
	err = tx.QueryRowContext(r.Context(), "SELECT report_json,stale FROM reports WHERE child_id=? AND source=?", child, source).Scan(&data, &stale)
	if err == sql.ErrNoRows {
		status := "empty"
		if jobStatus != "" {
			status = jobStatus
		}
		writeJSON(w, 200, map[string]any{"status": status, "source": source})
		return
	}
	if err != nil {
		writeError(w, 500, "INTERNAL_ERROR")
		return
	}
	var result report
	if err = json.Unmarshal([]byte(data), &result); err != nil {
		writeError(w, 500, "INTERNAL_ERROR")
		return
	}
	result.Stale = stale
	result.RefreshStatus = jobStatus
	writeJSON(w, 200, result)
}
