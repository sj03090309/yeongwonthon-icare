package api

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"reflect"
	"strings"
	"testing"
	"time"
)

func billingPOST(s *Server, path, token, body string, keys ...string) *httptest.ResponseRecorder {
	r := httptest.NewRequest(http.MethodPost, "/v1/billing/"+path, strings.NewReader(body))
	r.Header.Set("Content-Type", "application/json")
	if token != "" {
		r.Header.Set("Authorization", "Bearer "+token)
	}
	for _, key := range keys {
		r.Header.Add("Idempotency-Key", key)
	}
	w := httptest.NewRecorder()
	s.ServeHTTP(w, r)
	return w
}

func expectBillingResponse[T any](t *testing.T, w *httptest.ResponseRecorder, status int) T {
	t.Helper()
	var result T
	if w.Code != status {
		t.Fatalf("billing response: status=%d want=%d body=%s", w.Code, status, w.Body)
	}
	if err := json.Unmarshal(w.Body.Bytes(), &result); err != nil {
		t.Fatal(err)
	}
	return result
}

func expectBillingError(t *testing.T, w *httptest.ResponseRecorder, status int, code string) {
	t.Helper()
	body := expectBillingResponse[struct {
		Error struct {
			Code      string `json:"code"`
			RequestID string `json:"requestId"`
		} `json:"error"`
	}](t, w, status)
	if body.Error.Code != code || body.Error.RequestID == "" {
		t.Fatalf("billing error: want=%s body=%s", code, w.Body)
	}
}

func expectBillingPlan(t *testing.T, w *httptest.ResponseRecorder, id string) subscription {
	t.Helper()
	got := expectBillingResponse[subscription](t, w, http.StatusOK)
	wantBadge := ""
	if id != "basic" {
		wantBadge = id
	}
	if got.PlanID != id || got.Status != "active" || got.BillingMode != "simulated" ||
		got.MonthlyPriceKrw != map[string]int{"basic": 0, "blue": 9900, "gold": 19900}[id] ||
		(wantBadge == "" && got.Badge != nil) || (wantBadge != "" && (got.Badge == nil || *got.Badge != wantBadge)) ||
		!reflect.DeepEqual(got.AvailableBenefits, []string{"subscription_badge", "detailed_interests", "weekly_report", "enhanced_recommendations", "monthly_report", "multi_child_analysis"}) {
		t.Fatalf("subscription: plan=%s body=%s", id, w.Body)
	}
	if got.Entitlements.SubscriptionBadge != (id != "basic") ||
		got.Entitlements.DetailedInterests != (id != "basic") ||
		got.Entitlements.WeeklyReport != (id != "basic") ||
		got.Entitlements.EnhancedRecommendations != (id != "basic") ||
		got.Entitlements.MonthlyReport != (id == "gold") ||
		got.Entitlements.MultiChildAnalysis != (id == "gold") {
		t.Fatalf("subscription entitlements: plan=%s body=%s", id, w.Body)
	}
	if got.UpdatedAt != nil {
		if stamp, err := time.Parse(time.RFC3339Nano, *got.UpdatedAt); err != nil || stamp.Location() != time.UTC {
			t.Fatalf("invalid billing timestamp %q", *got.UpdatedAt)
		}
	}
	return got
}

func TestBillingCatalogAndParentProfile(t *testing.T) {
	s, err := New(Config{DatabasePath: t.TempDir() + "/test.sqlite3", DemoCode: "secret"})
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { s.Close() })
	_, parent := getSession(t, s, "parent")
	_, child := getSession(t, s, "child")

	w := callJSON(t, s, http.MethodGet, "/v1/billing/plans", parent, nil)
	catalog := expectBillingResponse[struct {
		BillingMode       string        `json:"billingMode"`
		Currency          string        `json:"currency"`
		Plans             []billingPlan `json:"plans"`
		AvailableBenefits []string      `json:"availableBenefits"`
	}](t, w, http.StatusOK)
	if catalog.BillingMode != "simulated" || catalog.Currency != "KRW" ||
		!reflect.DeepEqual(catalog.AvailableBenefits, []string{"subscription_badge", "detailed_interests", "weekly_report", "enhanced_recommendations", "monthly_report", "multi_child_analysis"}) {
		t.Fatalf("catalog: %s", w.Body)
	}
	wantPlans := []billingPlan{
		{PlanID: "basic", DisplayName: "BASIC", Benefits: []string{}},
		{PlanID: "blue", DisplayName: "BLUE", MonthlyPriceKrw: 9900, Badge: strPtr("blue"),
			Benefits: []string{"subscription_badge", "detailed_interests", "weekly_report", "enhanced_recommendations"}},
		{PlanID: "gold", DisplayName: "GOLD", MonthlyPriceKrw: 19900, Badge: strPtr("gold"),
			Benefits: []string{"subscription_badge", "detailed_interests", "weekly_report", "enhanced_recommendations", "monthly_report", "multi_child_analysis"}},
	}
	if !reflect.DeepEqual(catalog.Plans, wantPlans) {
		t.Fatalf("catalog plans: %s", w.Body)
	}
	defaultPlan := expectBillingPlan(t, callJSON(t, s, http.MethodGet, "/v1/me/subscription", parent, nil), "basic")
	if defaultPlan.UpdatedAt != nil {
		t.Fatal("parents without a subscription row must not get a change timestamp")
	}
	profile := expectBillingResponse[map[string]json.RawMessage](t, callJSON(t, s, http.MethodGet, "/v1/me", parent, nil), http.StatusOK)
	var profilePlan subscription
	if err := json.Unmarshal(profile["subscription"], &profilePlan); err != nil || !reflect.DeepEqual(profilePlan, defaultPlan) {
		t.Fatalf("parent /me subscription: %s", profile["subscription"])
	}
	profile = expectBillingResponse[map[string]json.RawMessage](t, callJSON(t, s, http.MethodGet, "/v1/me", child, nil), http.StatusOK)
	if _, present := profile["subscription"]; present {
		t.Fatal("child /me returned subscription")
	}
}

func TestBillingChangesAndRetriesSurviveRestart(t *testing.T) {
	path := t.TempDir() + "/test.sqlite3"
	config := Config{DatabasePath: path, DemoCode: "secret"}
	s, err := New(config)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { s.Close() })
	parentID, parent := getSession(t, s, "parent")
	_, stranger := getSession(t, s, "parent")

	noop := expectBillingPlan(t, billingPOST(s, "cancel", parent, "{}", "already-basic"), "basic")
	if noop.UpdatedAt != nil {
		t.Fatal("same-plan cancellation created a subscription")
	}
	blue := expectBillingPlan(t, billingPOST(s, "demo-checkout", parent, `{"planId":"blue"}`, "to-blue"), "blue")
	noop = expectBillingPlan(t, billingPOST(s, "demo-checkout", parent, `{"planId":"blue"}`, "already-blue"), "blue")
	if blue.UpdatedAt == nil || !reflect.DeepEqual(blue, noop) {
		t.Fatal("same-plan checkout changed the subscription")
	}
	gold := expectBillingPlan(t, billingPOST(s, "demo-checkout", parent, `{"planId":"gold"}`, "to-gold"), "gold")
	expectBillingError(t, billingPOST(s, "demo-checkout", parent, `{"planId":"gold"}`, "already-blue"), http.StatusConflict, "CONFLICT")
	expectBillingPlan(t, callJSON(t, s, http.MethodGet, "/v1/me/subscription", stranger, nil), "basic")

	if err := s.Close(); err != nil {
		t.Fatal(err)
	}
	reopened, err := New(config)
	if err != nil {
		t.Fatal(err)
	}
	s = reopened
	got := expectBillingPlan(t, callJSON(t, s, http.MethodGet, "/v1/me/subscription", parent, nil), "gold")
	if !reflect.DeepEqual(got, gold) || got.UpdatedAt == nil {
		t.Fatal("server restart lost the active subscription")
	}

	for _, key := range []string{"to-blue", "already-blue"} {
		expectBillingPlan(t, billingPOST(s, "demo-checkout", parent, `{"planId":"blue"}`, key), "gold")
	}
	expectBillingPlan(t, billingPOST(s, "cancel", parent, "{}", "already-basic"), "gold")
	cancelled := expectBillingPlan(t, billingPOST(s, "cancel", parent, "{}", "to-basic"), "basic")
	if cancelled.UpdatedAt == nil {
		t.Fatal("cancellation did not update the subscription record")
	}
	expectBillingPlan(t, billingPOST(s, "demo-checkout", parent, `{"planId":"gold"}`, "to-gold"), "basic")
	expectBillingError(t, billingPOST(s, "cancel", parent, "{}", "to-gold"), http.StatusConflict, "CONFLICT")

	// Reusing a key on a different parent does not disclose or change the first account.
	expectBillingPlan(t, billingPOST(s, "demo-checkout", stranger, `{"planId":"blue"}`, "to-gold"), "blue")
	expectBillingPlan(t, callJSON(t, s, http.MethodGet, "/v1/me/subscription", parent, nil), "basic")
	rows, err := s.db.Query(`SELECT previous_plan_id, plan_id, amount_krw, billing_mode FROM billing_events
		WHERE user_id=? ORDER BY rowid`, parentID)
	if err != nil {
		t.Fatal(err)
	}
	defer rows.Close()
	type event struct {
		previous, target string
		amount           int
	}
	var events []event
	for rows.Next() {
		var e event
		var mode string
		if err := rows.Scan(&e.previous, &e.target, &e.amount, &mode); err != nil {
			t.Fatal(err)
		}
		if mode != "simulated" {
			t.Fatalf("transaction mode: %s", mode)
		}
		events = append(events, e)
	}
	if err := rows.Err(); err != nil {
		t.Fatal(err)
	}
	if want := []event{{"basic", "blue", 9900}, {"blue", "gold", 19900}, {"gold", "basic", 0}}; !reflect.DeepEqual(events, want) {
		t.Fatalf("transactions: got=%v want=%v", events, want)
	}
}

func TestBillingAccessAndRequestValidation(t *testing.T) {
	path := t.TempDir() + "/test.sqlite3"
	s, err := New(Config{DatabasePath: path, DemoCode: "secret"})
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { s.Close() })
	_, parent := getSession(t, s, "parent")
	_, child := getSession(t, s, "child")
	_, expired := getSession(t, s, "parent")
	if _, err := s.db.Exec("UPDATE sessions SET expires_at=? WHERE token_hash=?", "2000-01-01T00:00:00Z", hashed(expired)); err != nil {
		t.Fatal(err)
	}
	for _, token := range []string{"", expired, child} {
		status, code := http.StatusUnauthorized, "UNAUTHENTICATED"
		if token == child {
			status, code = http.StatusForbidden, "FORBIDDEN"
		}
		expectBillingError(t, callJSON(t, s, http.MethodGet, "/v1/billing/plans", token, nil), status, code)
		expectBillingError(t, callJSON(t, s, http.MethodGet, "/v1/me/subscription", token, nil), status, code)
		expectBillingError(t, billingPOST(s, "demo-checkout", token, `{"planId":"blue"}`, "change"), status, code)
		expectBillingError(t, billingPOST(s, "cancel", token, "{}", "cancel"), status, code)
	}
	for _, keys := range [][]string{nil, {""}, {"bad key"}, {"a,b"}, {"a", "b"}, {strings.Repeat("x", 129)}} {
		expectBillingError(t, billingPOST(s, "demo-checkout", parent, `{"planId":"blue"}`, keys...), http.StatusBadRequest, "INVALID_REQUEST")
	}
	for _, body := range []string{"", "null", "[]", "{", "{}", `{"planId":"basic"}`, `{"planId":"platinum"}`, `{"planId":"blue","amountKrw":0}`, `{"planId":"blue","userId":"another"}`, `{"planId":"blue"} {}`} {
		expectBillingError(t, billingPOST(s, "demo-checkout", parent, body, "invalid-body"), http.StatusBadRequest, "INVALID_REQUEST")
	}
	for _, body := range []string{"", "null", "[]", `{"planId":"basic"}`} {
		expectBillingError(t, billingPOST(s, "cancel", parent, body, "invalid-body"), http.StatusBadRequest, "INVALID_REQUEST")
	}
	expectBillingPlan(t, callJSON(t, s, http.MethodGet, "/v1/me/subscription", parent, nil), "basic")

	if err := s.Close(); err != nil {
		t.Fatal(err)
	}
	reopened, err := New(Config{DatabasePath: path})
	if err != nil {
		t.Fatal(err)
	}
	s = reopened
	if w := callJSON(t, s, http.MethodGet, "/v1/billing/plans", parent, nil); w.Code != http.StatusOK {
		t.Fatalf("closed demo gate blocked read: %d %s", w.Code, w.Body)
	}
	expectBillingError(t, billingPOST(s, "demo-checkout", parent, `{"planId":"blue"}`, "no-demo"), http.StatusForbidden, "FORBIDDEN")
	expectBillingError(t, billingPOST(s, "cancel", parent, "{}", "no-demo"), http.StatusForbidden, "FORBIDDEN")
	expectBillingPlan(t, callJSON(t, s, http.MethodGet, "/v1/me/subscription", parent, nil), "basic")

	if err := s.Close(); err != nil {
		t.Fatal(err)
	}
	s, err = New(Config{DatabasePath: path, SimulatedBilling: true})
	if err != nil {
		t.Fatal(err)
	}
	expectBillingError(t, billingPOST(s, "demo-checkout", child, `{"planId":"blue"}`, "child-checkout"), http.StatusForbidden, "FORBIDDEN")
	expectBillingPlan(t, billingPOST(s, "demo-checkout", parent, `{"planId":"blue"}`, "trial-blue"), "blue")
	expectBillingPlan(t, billingPOST(s, "demo-checkout", parent, `{"planId":"gold"}`, "trial-gold"), "gold")
	expectBillingPlan(t, billingPOST(s, "cancel", parent, "{}", "trial-cancel"), "basic")
}

func TestConcurrentBillingKeysRecordOneChange(t *testing.T) {
	s, err := New(Config{DatabasePath: t.TempDir() + "/test.sqlite3", DemoCode: "secret"})
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { s.Close() })
	id, token := getSession(t, s, "parent")
	const requests = 8
	start := make(chan struct{})
	results := make(chan *httptest.ResponseRecorder, requests)
	for i := range requests {
		target := "blue"
		if i%2 != 0 {
			target = "gold"
		}
		go func() {
			<-start
			results <- billingPOST(s, "demo-checkout", token, `{"planId":"`+target+`"}`, "shared-key")
		}()
	}
	close(start)
	counts := map[int]int{}
	for range requests {
		w := <-results
		counts[w.Code]++
	}
	if counts[http.StatusOK] != requests/2 || counts[http.StatusConflict] != requests/2 {
		t.Fatalf("concurrent statuses: %v", counts)
	}
	var events int
	if err := s.db.QueryRow("SELECT count(*) FROM billing_events WHERE user_id=?", id).Scan(&events); err != nil || events != 1 {
		t.Fatalf("concurrent event count: %d, %v", events, err)
	}
}

func TestBillingFailurePreservesPlanAndReleasesKey(t *testing.T) {
	s, err := New(Config{DatabasePath: t.TempDir() + "/test.sqlite3", DemoCode: "secret"})
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { s.Close() })
	_, token := getSession(t, s, "parent")
	expectBillingPlan(t, billingPOST(s, "demo-checkout", token, `{"planId":"blue"}`, "to-blue"), "blue")
	if _, err := s.db.Exec(`CREATE TRIGGER fail_billing_event BEFORE INSERT ON billing_events
		WHEN NEW.plan_id='gold' BEGIN SELECT RAISE(ABORT, 'test failure'); END`); err != nil {
		t.Fatal(err)
	}
	expectBillingError(t, billingPOST(s, "demo-checkout", token, `{"planId":"gold"}`, "retry"), http.StatusInternalServerError, "INTERNAL_ERROR")
	expectBillingPlan(t, callJSON(t, s, http.MethodGet, "/v1/me/subscription", token, nil), "blue")
	if _, err := s.db.Exec("DROP TRIGGER fail_billing_event"); err != nil {
		t.Fatal(err)
	}
	expectBillingPlan(t, billingPOST(s, "demo-checkout", token, `{"planId":"gold"}`, "retry"), "gold")
}
