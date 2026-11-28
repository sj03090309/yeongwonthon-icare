package api

import (
	"database/sql"
	"encoding/json"
	"math"
	"net/http"
	"sort"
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
	Status        string            `json:"status"`
	Source        string            `json:"source"`
	GeneratedAt   string            `json:"generatedAt"`
	AnalysisMode  string            `json:"analysisMode"`
	ModelStatus   string            `json:"modelStatus"`
	Coverage      map[string]any    `json:"coverage"`
	Interests     []reportInterest  `json:"interests"`
	Situation     map[string]any    `json:"situation"`
	Actions       []any             `json:"actions"`
	RelatedTopics []string          `json:"relatedTopics"`
	Limits        []string          `json:"limits"`
	Stale         bool              `json:"stale,omitempty"`
	Period        map[string]string `json:"period"`
	RefreshStatus string            `json:"refreshStatus,omitempty"`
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
		var row usageRow
		if err = rows.Scan(&data); err != nil {
			return nil, err
		}
		if err = json.Unmarshal([]byte(data), &row); err != nil {
			return nil, err
		}
		result = append(result, row)
	}
	return result, rows.Err()
}

func buildReport(rows, history []usageRow, source string, end time.Time) report {
	type group struct {
		key, category   string
		total, sessions int64
		days            map[string]bool
		evidence        []string
		score           float64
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
		key := rowKey(row)
		g := groups[key]
		if g == nil {
			name := row.AppKey
			if name == "" {
				name = row.Category
			}
			g = &group{key: name, category: row.Category, days: map[string]bool{}}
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
		interests = append(interests, reportInterest{Keyword: g.key, Category: g.category, Score: int(math.Round(g.score / maxScore * 100)), Confidence: "low", EvidenceIDs: g.evidence, Description: "해당 앱 또는 분류의 이용 시간이 관측되었습니다."})
	}
	status := "ready"
	if len(groups) == 0 {
		status = "insufficient"
	}
	kind := "insufficient_baseline"
	message := "변화 분석에 필요한 충분한 기준 기간이 없습니다."
	// A baseline is considered complete only if all seven previous dates have explicitly complete observations.
	complete := map[string]bool{}
	total := map[string]int64{}
	night := map[string]int64{}
	bands := map[string]map[string]int64{}
	incomplete := map[string]bool{}
	for _, row := range history {
		if row.Quality != "complete" {
			incomplete[row.LocalDate] = true
		}
		complete[row.LocalDate] = true
		if row.DurationMs != nil {
			total[row.LocalDate] += *row.DurationMs
		}
		if row.NightDurationMs != nil {
			night[row.LocalDate] += *row.NightDurationMs
		}
		if bands[row.LocalDate] == nil {
			bands[row.LocalDate] = map[string]int64{}
		}
		for k, v := range row.TimeBands {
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
	if baseline && complete[today] && !incomplete[today] {
		nowTotal, baseTotal := float64(total[today]), float64(totalSum)/7
		nowNight, baseNight := float64(night[today]), float64(nightSum)/7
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
				for k, v := range bands[today] {
					if math.Abs(float64(v)/nowTotal-(float64(bandSum[k])/7)/baseTotal) >= .30 {
						kind = "routine_shift"
						break
					}
				}
			}
		}
		message = "관측된 이용 통계를 이전 기간과 비교했습니다."
	}
	return report{Status: status, Source: source, GeneratedAt: time.Now().UTC().Format(time.RFC3339Nano), AnalysisMode: "rule_based", ModelStatus: "unavailable", Coverage: map[string]any{"days": len(days), "quality": "limited"}, Interests: interests, Situation: map[string]any{"kind": kind, "icon": "neutral", "evidenceIds": []string{}, "message": message}, Actions: []any{}, RelatedTopics: []string{}, Limits: []string{"앱 이용 통계만으로 실제 활동이나 감정을 확정할 수 없습니다.", "변화 분석은 관측 범위와 품질에 영향을 받습니다."}}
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
	s.generateReport(w, r, u, body, end)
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
	rows, err := loadRows(tx, r, child, body.Source, body.Period.From, body.Period.To)
	if err != nil {
		writeError(w, 500, "INTERNAL_ERROR")
		return
	}
	history, err := loadRows(tx, r, child, body.Source, end.AddDate(0, 0, -7).Format("2006-01-02"), body.Period.To)
	if err != nil {
		writeError(w, 500, "INTERNAL_ERROR")
		return
	}
	input, _ := json.Marshal([]any{1, s.config.ModelVersion, s.config.Analyzer != nil, body, rows, history})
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
	callModel := false
	if s.config.Analyzer != nil && len(result.Interests) > 0 {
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
		output, modelErr := s.config.Analyzer.Analyze(r.Context(), modelInput(rows))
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
	currentInput, _ := json.Marshal([]any{1, s.config.ModelVersion, s.config.Analyzer != nil, body, current, currentHistory})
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
	if result.ModelStatus == "error" && oldJSON != "" {
		var old report
		if json.Unmarshal([]byte(oldJSON), &old) == nil && old.Status == "ready" && old.Period["from"] == body.Period.From && old.Period["to"] == body.Period.To {
			old.Stale = true
			old.ModelStatus = "error"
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
