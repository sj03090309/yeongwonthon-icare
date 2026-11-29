package api

import (
	"encoding/json"
	"net/http"
	"strings"
	"testing"
)

func TestAppPoliciesAuthorizationPersistenceAndDeletion(t *testing.T) {
	s, err := New(Config{DatabasePath: t.TempDir() + "/db.sqlite3", DemoCode: "secret"})
	if err != nil {
		t.Fatal(err)
	}
	defer s.Close()
	parent, id, child := testFamily(t, s)
	_, outsider := getSession(t, s, "parent")
	_, otherChild := getSession(t, s, "child")
	path := "/v1/children/" + id + "/app-policies"
	key := strings.Repeat("a", 64)
	request := func(method, path, token string, body any, want int) {
		t.Helper()
		w := callJSON(t, s, method, path, token, body)
		if w.Code != want {
			t.Fatalf("%s %s: got %d want %d: %s", method, path, w.Code, want, w.Body)
		}
	}
	payload := map[string]any{"appKey": key, "mode": "block"}
	request(http.MethodPut, path, outsider, payload, 403)
	request(http.MethodGet, path, outsider, nil, 403)
	request(http.MethodPut, path, child, payload, 403)
	request(http.MethodGet, "/v1/me/app-policies", parent, nil, 403)
	request(http.MethodPut, path, parent, payload, 200)
	for _, p := range []map[string]any{{"appKey": key, "mode": "limit", "dailyLimitMs": 60000}, {"appKey": key, "mode": "allow"}} {
		request(http.MethodPut, path, parent, p, 200)
	}
	for _, p := range []map[string]any{{"appKey": "bad", "mode": "block"}, {"appKey": strings.Repeat("A", 64), "mode": "block"}, {"appKey": key, "mode": "invalid"}, {"appKey": key, "mode": "limit"}, {"appKey": key, "mode": "limit", "dailyLimitMs": 59999}, {"appKey": key, "mode": "limit", "dailyLimitMs": 86400001}, {"appKey": key, "mode": "block", "dailyLimitMs": 60000}} {
		request(http.MethodPut, path, parent, p, 422)
	}
	for _, x := range []struct{ path, token string }{{path, parent}, {"/v1/me/app-policies", child}} {
		w := callJSON(t, s, http.MethodGet, x.path, x.token, nil)
		var got struct {
			Policies []struct {
				AppKey string `json:"appKey"`
				Mode   string `json:"mode"`
				Limit  *int64 `json:"dailyLimitMs"`
			} `json:"policies"`
		}
		if err := json.Unmarshal(w.Body.Bytes(), &got); err != nil || w.Code != 200 || len(got.Policies) != 1 || got.Policies[0].AppKey != key || got.Policies[0].Mode != "allow" || got.Policies[0].Limit != nil {
			t.Fatalf("policy read: %d %s %v", w.Code, w.Body, err)
		}
	}
	request(http.MethodGet, "/v1/me/app-policies", otherChild, nil, 403)
	request(http.MethodPut, "/v1/me/consent", child, map[string]any{"version": "v1", "scopes": []string{"usage"}, "enabled": false}, 200)
	request(http.MethodGet, path, parent, nil, 403)
	request(http.MethodPut, path, parent, payload, 403)
	request(http.MethodGet, "/v1/me/app-policies", child, nil, 403)
	request(http.MethodDelete, "/v1/me/activity-data", child, nil, 200)
	var count int
	if err := s.db.QueryRow("SELECT COUNT(*) FROM app_policies WHERE child_id=?", id).Scan(&count); err != nil || count != 0 {
		t.Fatalf("deleted policy count=%d err=%v", count, err)
	}
}
