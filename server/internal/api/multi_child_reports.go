package api

import (
	"net/http"
	"sort"
	"time"
)

// multiChildReport includes only children whose usage consent is active in the
// same snapshot as the family and subscription checks.
func (s *Server) multiChildReport(w http.ResponseWriter, r *http.Request) {
	u, ok := s.role(w, r, "parent")
	if !ok {
		return
	}
	source, kind := r.URL.Query().Get("source"), r.URL.Query().Get("period")
	end, err := time.Parse("2006-01-02", r.URL.Query().Get("end"))
	days := 0
	switch kind {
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
	if !sub.Entitlements.MultiChildAnalysis {
		writeError(w, 403, "FORBIDDEN")
		return
	}
	rows, err := tx.QueryContext(r.Context(), `SELECT c.user_id FROM family_members p JOIN family_members c ON c.family_id=p.family_id WHERE p.user_id=? AND p.role='parent' AND c.role='child' ORDER BY c.user_id`, u.ID)
	if err != nil {
		writeError(w, 500, "INTERNAL_ERROR")
		return
	}
	ids := []string{}
	for rows.Next() {
		var id string
		if err = rows.Scan(&id); err != nil {
			break
		}
		ids = append(ids, id)
	}
	if err == nil {
		err = rows.Err()
	}
	rows.Close()
	if err != nil {
		writeError(w, 500, "INTERNAL_ERROR")
		return
	}
	date := func(t time.Time) string { return t.Format("2006-01-02") }
	from := end.AddDate(0, 0, 1-days)
	children := []any{}
	shared := map[string]int{}
	categoryEvidence := map[string][]map[string]string{}
	observedChildren := 0
	for _, id := range ids {
		allowed, err := consentOK(r.Context(), tx, id, "")
		if err != nil {
			writeError(w, 500, "INTERNAL_ERROR")
			return
		}
		if !allowed {
			continue
		}
		usage, err := loadRows(tx, r, id, source, date(from), date(end))
		if err != nil {
			writeError(w, 500, "INTERNAL_ERROR")
			return
		}
		observed := observePeriod(usage)
		if len(observed.Topics) > 0 {
			observedChildren++
		}
		quality := "partial"
		if observed.fullyObserved(days) {
			quality = "complete"
		}
		if len(observed.Days) == 0 {
			quality = "unavailable"
		}
		categories := map[string]bool{}
		for _, topic := range observed.Topics {
			categories[topic.Category] = true
			for _, evidenceID := range topic.EvidenceIDs {
				categoryEvidence[topic.Category] = append(categoryEvidence[topic.Category], map[string]string{"childId": id, "evidenceId": evidenceID})
			}
		}
		for category := range categories {
			shared[category]++
		}
		children = append(children, map[string]any{"childId": id, "observedDurationMs": observed.Total, "coverage": map[string]any{"observedDays": len(observed.Days), "expectedDays": days, "quality": quality}, "topics": observed.Topics})
	}
	commonCategories := []string{}
	for category, count := range shared {
		if count >= 2 {
			commonCategories = append(commonCategories, category)
		}
	}
	sort.Strings(commonCategories)
	activities := []map[string]any{}
	for _, category := range commonCategories {
		refs := categoryEvidence[category]
		ids := []string{}
		for _, ref := range refs {
			ids = append(ids, ref["evidenceId"])
		}
		activities = append(activities, map[string]any{"category": category, "message": category + " 분야에서 각자 재미있어하는 것을 이야기하고 함께 해 볼 활동을 골라보세요.", "evidenceIds": ids, "evidence": refs})
	}
	if len(activities) == 0 && observedChildren >= 2 {
		activities = append(activities, map[string]any{"category": "", "message": "가족이 각자 좋아하는 활동을 소개하고 번갈아 함께 해 보세요.", "evidenceIds": []string{}, "evidence": []any{}})
	}
	writeJSON(w, 200, map[string]any{"source": source, "kind": kind, "period": map[string]string{"from": date(from), "to": date(end)}, "children": children, "sharedCategories": commonCategories, "familyActivities": activities, "limits": []string{"동의한 자녀의 관측된 기록만 포함합니다.", "기록이 없는 날짜를 사용 시간이 0인 날짜로 취급하지 않습니다.", "앱 이용 통계만으로 앱 안의 콘텐츠나 자녀의 감정을 알 수 없습니다."}})
}
