package api

import (
	"bytes"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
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
	join := map[string]any{"code": invite.Code, "consentVersion": "v1", "scopes": []string{"usage"}, "displayName": "하린"}
	invalid := map[string]any{"code": invite.Code, "consentVersion": "v1", "scopes": []string{"usage"}, "displayName": strings.Repeat("가", 31)}
	if w = postJSON(t, s, "/v1/families/join", child, invalid); w.Code != http.StatusUnprocessableEntity {
		t.Fatalf("invalid display name: %d %s", w.Code, w.Body)
	}
	if w = postJSON(t, s, "/v1/families/join", child, join); w.Code != 200 {
		t.Fatalf("join: %d %s", w.Code, w.Body)
	}
	if w = postJSON(t, s, "/v1/families/join", second, join); w.Code != 409 {
		t.Fatalf("reuse: %d %s", w.Code, w.Body)
	}
	w = callJSON(t, s, http.MethodGet, "/v1/me", parent, nil)
	var parentMe struct {
		Children []struct {
			DisplayName string `json:"displayName"`
		} `json:"children"`
	}
	if err := json.Unmarshal(w.Body.Bytes(), &parentMe); err != nil || len(parentMe.Children) != 1 || parentMe.Children[0].DisplayName != "하린" {
		t.Fatalf("child display name: %s (%v)", w.Body, err)
	}
	w = callJSON(t, s, http.MethodGet, "/v1/me", child, nil)
	var me struct {
		Family struct {
			ID string `json:"id"`
		} `json:"family"`
		Scopes       []string `json:"scopes"`
		Capabilities struct {
			UsageCollectionConsent bool   `json:"usageCollectionConsent"`
			UsageGoalEnforcement   string `json:"usageGoalEnforcement"`
		} `json:"capabilities"`
	}
	if err = json.Unmarshal(w.Body.Bytes(), &me); err != nil || me.Family.ID != family.ID || len(me.Scopes) != 1 || me.Scopes[0] != "usage" || !me.Capabilities.UsageCollectionConsent || me.Capabilities.UsageGoalEnforcement != "unsupported" {
		t.Fatalf("me: %s %v", w.Body, err)
	}
	w = callJSON(t, s, http.MethodPut, "/v1/me/consent", child, map[string]any{"version": "v1", "scopes": []string{"usage"}, "enabled": false})
	if w.Code != 200 {
		t.Fatalf("revoke: %d %s", w.Code, w.Body)
	}
	w = callJSON(t, s, http.MethodGet, "/v1/me", child, nil)
	if err = json.Unmarshal(w.Body.Bytes(), &me); err != nil || len(me.Scopes) != 0 || me.Capabilities.UsageCollectionConsent {
		t.Fatalf("revoked: %s %v", w.Body, err)
	}
}

func TestParentCanDiscoverOnlyOwnChildren(t *testing.T) {
	s, err := New(Config{DatabasePath: t.TempDir() + "/db.sqlite3", DemoCode: "secret"})
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { s.Close() })
	parent, childID, child := testFamily(t, s)
	_, outsider := getSession(t, s, "parent")
	for _, tc := range []struct{ token, expected string }{{parent, childID}, {outsider, ""}, {child, ""}} {
		w := callJSON(t, s, http.MethodGet, "/v1/me", tc.token, nil)
		var result struct {
			Children []struct {
				ID string `json:"id"`
			} `json:"children"`
		}
		if err := json.Unmarshal(w.Body.Bytes(), &result); err != nil || w.Code != 200 {
			t.Fatalf("me: %d %s (%v)", w.Code, w.Body, err)
		}
		if tc.expected == "" && len(result.Children) != 0 {
			t.Fatalf("unexpected children: %s", w.Body)
		}
		if tc.expected != "" && (len(result.Children) != 1 || result.Children[0].ID != tc.expected) {
			t.Fatalf("missing child: %s", w.Body)
		}
	}
}

func TestExpiredInvitationDoesNotCreateMembership(t *testing.T) {
	s, err := New(Config{DatabasePath: t.TempDir() + "/db.sqlite3", DemoCode: "secret"})
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { s.Close() })
	_, parent := getSession(t, s, "parent")
	childID, child := getSession(t, s, "child")
	w := postJSON(t, s, "/v1/families", parent, map[string]any{})
	var family struct {
		ID string `json:"familyId"`
	}
	if err := json.Unmarshal(w.Body.Bytes(), &family); err != nil || w.Code != 200 {
		t.Fatalf("family: %s (%v)", w.Body, err)
	}
	w = postJSON(t, s, "/v1/families/"+family.ID+"/invites", parent, nil)
	var invite struct {
		Code string `json:"code"`
	}
	if err := json.Unmarshal(w.Body.Bytes(), &invite); err != nil || w.Code != 200 {
		t.Fatalf("invite: %s (%v)", w.Body, err)
	}
	if _, err := s.db.Exec("UPDATE invites SET expires_at=? WHERE code_hash=?", "2000-01-01T00:00:00Z", hashed(invite.Code)); err != nil {
		t.Fatal(err)
	}
	w = postJSON(t, s, "/v1/families/join", child, map[string]any{"code": invite.Code, "consentVersion": "v1", "scopes": []string{"usage"}})
	if w.Code != 409 {
		t.Fatalf("expired invite: %d %s", w.Code, w.Body)
	}
	var count int
	if err := s.db.QueryRow("SELECT count(*) FROM family_members WHERE user_id=?", childID).Scan(&count); err != nil || count != 0 {
		t.Fatalf("expired membership: %d (%v)", count, err)
	}
	if err := s.db.QueryRow("SELECT count(*) FROM consents WHERE child_id=?", childID).Scan(&count); err != nil || count != 0 {
		t.Fatalf("expired consent: %d (%v)", count, err)
	}
}

func TestInvitationAttemptsAreRateLimited(t *testing.T) {
	s, err := New(Config{DatabasePath: t.TempDir() + "/db.sqlite3", DemoCode: "secret"})
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { s.Close() })
	_, child := getSession(t, s, "child")
	for i := 0; i < 11; i++ {
		w := postJSON(t, s, "/v1/families/join", child, map[string]any{"code": "invalid", "consentVersion": "v1", "scopes": []string{"usage"}})
		want := http.StatusConflict
		if i == 10 {
			want = http.StatusTooManyRequests
		}
		if w.Code != want {
			t.Fatalf("attempt %d: got %d want %d: %s", i+1, w.Code, want, w.Body)
		}
	}
}
