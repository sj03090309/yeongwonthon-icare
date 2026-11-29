package api

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
)

func multiChildCall(s *Server, path, token string) *httptest.ResponseRecorder {
	r := httptest.NewRequest(http.MethodGet, path, nil)
	if token != "" {
		r.Header.Set("Authorization", "Bearer "+token)
	}
	w := httptest.NewRecorder()
	s.multiChildReport(w, r)
	return w
}

func TestMultiChildReportEntitlementConsentAndIsolation(t *testing.T) {
	s, err := New(Config{DatabasePath: t.TempDir() + "/db", DemoCode: "secret"})
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { s.Close() })
	parent, firstID, first := testFamily(t, s)
	_, otherID, _ := testFamily(t, s)
	secondID, second := getSession(t, s, "child")
	var familyID string
	if err := s.db.QueryRow("SELECT family_id FROM family_members WHERE user_id=?", firstID).Scan(&familyID); err != nil {
		t.Fatal(err)
	}
	w := postJSON(t, s, "/v1/families/"+familyID+"/invites", parent, nil)
	var invitation struct {
		Code string `json:"code"`
	}
	if err := json.Unmarshal(w.Body.Bytes(), &invitation); err != nil || w.Code != 200 {
		t.Fatalf("invite: %d %s", w.Code, w.Body)
	}
	w = postJSON(t, s, "/v1/families/join", second, map[string]any{"code": invitation.Code, "consentVersion": "v1", "scopes": []string{"usage"}})
	if w.Code != 200 {
		t.Fatalf("join: %d %s", w.Code, w.Body)
	}
	for _, token := range []string{first, second} {
		if w := postJSON(t, s, "/v1/activity/batches", token, sampleBatch("batch", 1000)); w.Code != 200 {
			t.Fatalf("batch: %d %s", w.Code, w.Body)
		}
	}
	path := "/v1/reports/multi-child?source=synthetic&period=weekly&end=" + sampleBatchEnd.Format("2006-01-02")
	if w := multiChildCall(s, path, parent); w.Code != 403 {
		t.Fatalf("basic: %d %s", w.Code, w.Body)
	}
	if w := billingPOST(s, "demo-checkout", parent, `{"planId":"blue"}`, "blue"); w.Code != 200 {
		t.Fatal(w.Body)
	}
	if w := multiChildCall(s, path, parent); w.Code != 403 {
		t.Fatalf("blue: %d %s", w.Code, w.Body)
	}
	if w := billingPOST(s, "demo-checkout", parent, `{"planId":"gold"}`, "gold"); w.Code != 200 {
		t.Fatal(w.Body)
	}
	w = multiChildCall(s, path, parent)
	var body struct {
		FamilyActivities []struct {
			Message     string   `json:"message"`
			Category    string   `json:"category"`
			EvidenceIDs []string `json:"evidenceIds"`
		} `json:"familyActivities"`
		Children []struct {
			ChildID            string `json:"childId"`
			ObservedDurationMs int64  `json:"observedDurationMs"`
			Coverage           struct {
				ObservedDays int    `json:"observedDays"`
				Quality      string `json:"quality"`
			} `json:"coverage"`
		} `json:"children"`
	}
	if err := json.Unmarshal(w.Body.Bytes(), &body); err != nil || w.Code != 200 || len(body.Children) != 2 {
		t.Fatalf("gold: %d %s %v", w.Code, w.Body, err)
	}
	if len(body.FamilyActivities) == 0 || body.FamilyActivities[0].Message == "" || body.FamilyActivities[0].Category == "" || len(body.FamilyActivities[0].EvidenceIDs) == 0 {
		t.Fatalf("shared activity must cite observed records: %s", w.Body)
	}
	for _, child := range body.Children {
		if (child.ChildID != firstID && child.ChildID != secondID) || child.ObservedDurationMs != 1000 || child.Coverage.ObservedDays != 1 || child.Coverage.Quality != "partial" {
			t.Fatalf("unexpected child: %s", w.Body)
		}
	}
	if strings.Contains(w.Body.String(), otherID) {
		t.Fatal("other family data leaked")
	}
	otherTopic := sampleBatch("other-topic", 1000)
	otherTopic["usage"].([]map[string]any)[0]["category"] = "education"
	if w = postJSON(t, s, "/v1/activity/batches", second, otherTopic); w.Code != 200 {
		t.Fatalf("different category: %d %s", w.Code, w.Body)
	}
	w = multiChildCall(s, path, parent)
	var different struct {
		SharedCategories []string `json:"sharedCategories"`
		FamilyActivities []struct {
			Message  string `json:"message"`
			Category string `json:"category"`
		} `json:"familyActivities"`
	}
	if err := json.Unmarshal(w.Body.Bytes(), &different); err != nil || len(different.SharedCategories) != 0 || len(different.FamilyActivities) != 1 || different.FamilyActivities[0].Category != "" || different.FamilyActivities[0].Message == "" {
		t.Fatalf("different observed categories should offer a general activity: %s %v", w.Body, err)
	}
	if w = callJSON(t, s, http.MethodPut, "/v1/me/consent", second, map[string]any{"version": "v1", "scopes": []string{"usage"}, "enabled": false}); w.Code != 200 {
		t.Fatal(w.Body)
	}
	w = multiChildCall(s, path, parent)
	if w.Code != 200 || strings.Contains(w.Body.String(), secondID) {
		t.Fatalf("revoked child leaked: %d %s", w.Code, w.Body)
	}
	var after struct {
		FamilyActivities []any `json:"familyActivities"`
	}
	if err := json.Unmarshal(w.Body.Bytes(), &after); err != nil || len(after.FamilyActivities) != 0 {
		t.Fatalf("activity after consent withdrawal: %s %v", w.Body, err)
	}
	if w = multiChildCall(s, path, first); w.Code != 403 {
		t.Fatalf("child access: %d %s", w.Code, w.Body)
	}
	if w = multiChildCall(s, path, ""); w.Code != 401 {
		t.Fatalf("anonymous: %d %s", w.Code, w.Body)
	}
	for _, query := range []string{"source=bad&period=weekly&end=2026-01-01", "source=live&period=annual&end=2026-01-01", "source=live&period=weekly&end=not-a-date"} {
		if w = multiChildCall(s, "/v1/reports/multi-child?"+query, parent); w.Code != 422 {
			t.Fatalf("bad query: %d %s", w.Code, w.Body)
		}
	}
	if w = multiChildCall(s, strings.Replace(path, "period=weekly", "period=monthly", 1), parent); w.Code != 200 {
		t.Fatalf("monthly: %d %s", w.Code, w.Body)
	}
}
