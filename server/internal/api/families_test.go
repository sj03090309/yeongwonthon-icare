package api

import (
	"bytes"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"testing"
)

func callJSON(t *testing.T, s *Server, method, path, token string, body any) *httptest.ResponseRecorder {
	t.Helper()
	var data []byte
	if body != nil {
		data, _ = json.Marshal(body)
	}
	r := httptest.NewRequest(method, path, bytes.NewReader(data))
	if token != "" {
		r.Header.Set("Authorization", "Bearer "+token)
	}
	w := httptest.NewRecorder()
	s.ServeHTTP(w, r)
	return w
}

func getSession(t *testing.T, s *Server, role string) (string, string) {
	t.Helper()
	w := postJSON(t, s, "/v1/sessions/demo", "", map[string]string{"role": role, "demo_access_code": "secret"})
	if w.Code != 200 {
		t.Fatalf("session: %d %s", w.Code, w.Body)
	}
	var result struct {
		Token string `json:"token"`
		User  struct {
			ID string `json:"id"`
		} `json:"user"`
	}
	if err := json.Unmarshal(w.Body.Bytes(), &result); err != nil {
		t.Fatal(err)
	}
	return result.User.ID, result.Token
}

func TestFamilyJoinConsentAndAccess(t *testing.T) {
	s, err := New(Config{DatabasePath: t.TempDir() + "/db.sqlite3", DemoCode: "secret"})
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { s.Close() })
	_, parent := getSession(t, s, "parent")
	_, stranger := getSession(t, s, "parent")
	_, child := getSession(t, s, "child")
	_, second := getSession(t, s, "child")
	w := postJSON(t, s, "/v1/families", parent, map[string]any{})
	if w.Code != 200 {
		t.Fatalf("family: %d %s", w.Code, w.Body)
	}
	var family struct {
		ID string `json:"familyId"`
	}
	json.Unmarshal(w.Body.Bytes(), &family)
	path := "/v1/families/" + family.ID + "/invites"
	if w = postJSON(t, s, path, stranger, nil); w.Code != 403 {
		t.Fatalf("stranger invite: %d", w.Code)
	}
	w = postJSON(t, s, path, parent, nil)
	if w.Code != 200 {
		t.Fatalf("invite: %d %s", w.Code, w.Body)
	}
	var invite struct {
		Code string `json:"code"`
	}
	json.Unmarshal(w.Body.Bytes(), &invite)
	join := map[string]any{"code": invite.Code, "consentVersion": "v1", "scopes": []string{"usage"}}
	if w = postJSON(t, s, "/v1/families/join", child, join); w.Code != 200 {
		t.Fatalf("join: %d %s", w.Code, w.Body)
	}
	if w = postJSON(t, s, "/v1/families/join", second, join); w.Code != 409 {
		t.Fatalf("reuse: %d %s", w.Code, w.Body)
	}
	w = callJSON(t, s, http.MethodGet, "/v1/me", child, nil)
	var me struct {
		Family struct {
			ID string `json:"id"`
		} `json:"family"`
		Scopes []string `json:"scopes"`
	}
	if err = json.Unmarshal(w.Body.Bytes(), &me); err != nil || me.Family.ID != family.ID || len(me.Scopes) != 1 || me.Scopes[0] != "usage" {
		t.Fatalf("me: %s %v", w.Body, err)
	}
	w = callJSON(t, s, http.MethodPut, "/v1/me/consent", child, map[string]any{"version": "v1", "scopes": []string{"usage"}, "enabled": false})
	if w.Code != 200 {
		t.Fatalf("revoke: %d %s", w.Code, w.Body)
	}
	w = callJSON(t, s, http.MethodGet, "/v1/me", child, nil)
	if err = json.Unmarshal(w.Body.Bytes(), &me); err != nil || len(me.Scopes) != 0 {
		t.Fatalf("revoked: %s %v", w.Body, err)
	}
}
