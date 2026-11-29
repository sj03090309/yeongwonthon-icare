package api

import (
	"encoding/json"
	"net/http"
	"strings"
	"testing"
	"time"
)

func TestChildDeviceEnrollmentAndResume(t *testing.T) {
	s, err := New(Config{DatabasePath: t.TempDir() + "/db.sqlite3", DemoCode: "secret"})
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { s.Close() })
	_, parent := getSession(t, s, "parent")
	s.config.DemoCode = ""

	var family struct {
		ID string `json:"familyId"`
	}
	w := postJSON(t, s, "/v1/families", parent, map[string]string{})
	if err := json.Unmarshal(w.Body.Bytes(), &family); w.Code != 200 || err != nil || family.ID == "" {
		t.Fatalf("create family: %d %s (%v)", w.Code, w.Body, err)
	}
	var invite struct {
		Code string `json:"code"`
	}
	w = postJSON(t, s, "/v1/families/"+family.ID+"/invites", parent, nil)
	if err := json.Unmarshal(w.Body.Bytes(), &invite); w.Code != 200 || err != nil || invite.Code == "" {
		t.Fatalf("create invite: %d %s (%v)", w.Code, w.Body, err)
	}

	const endpoint = "/v1/sessions/child"
	device := strings.Repeat("a", 64)
	resume := map[string]string{"device_credential": device}
	w = postJSON(t, s, endpoint, "", resume)
	if w.Code != http.StatusNotFound {
		t.Fatalf("unknown device resume: %d %s", w.Code, w.Body)
	}
	enroll := map[string]any{
		"device_credential": device, "code": invite.Code,
		"consentVersion": "v1", "scopes": []string{}, "displayName": "하린",
	}
	postSession := func(body any) sessionResponse {
		t.Helper()
		w := postJSON(t, s, endpoint, "", body)
		var session sessionResponse
		if err := json.Unmarshal(w.Body.Bytes(), &session); w.Code != 200 || err != nil ||
			session.Token == "" || session.User.ID == "" || session.User.Role != "child" {
			t.Fatalf("child session: %d %s (%v)", w.Code, w.Body, err)
		}
		return session
	}
	first := postSession(enroll)
	for _, request := range []any{enroll, resume} {
		session := postSession(request)
		if session.User.ID != first.User.ID || session.Token == first.Token {
			t.Fatal("expected a fresh session for the same linked child")
		}
	}
	w = callJSON(t, s, http.MethodGet, "/v1/me", first.Token, nil)
	var me struct {
		Family struct {
			ID string `json:"id"`
		} `json:"family"`
		Scopes []string `json:"scopes"`
	}
	if err := json.Unmarshal(w.Body.Bytes(), &me); w.Code != 200 || err != nil || me.Family.ID != family.ID || len(me.Scopes) != 0 {
		t.Fatalf("child family or consent: %d %s (%v)", w.Code, w.Body, err)
	}
	enroll["device_credential"] = strings.Repeat("b", 64)
	w = postJSON(t, s, endpoint, "", enroll)
	if w.Code != http.StatusConflict {
		t.Fatalf("invite reuse from another device: %d %s", w.Code, w.Body)
	}
	if _, err := s.db.Exec("INSERT INTO member_state VALUES(?, 'suspended', 1)", first.User.ID); err != nil {
		t.Fatal(err)
	}
	w = postJSON(t, s, endpoint, "", resume)
	if w.Code != http.StatusForbidden {
		t.Fatalf("suspended child resumed: %d %s", w.Code, w.Body)
	}
}

func TestChildDeviceResumePreservesPreviouslyLinkedAccount(t *testing.T) {
	s, err := New(Config{DatabasePath: t.TempDir() + "/db.sqlite3"})
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { s.Close() })
	device := strings.Repeat("c", 64)
	const child = "previously-linked"
	now := time.Now().UTC().Format(time.RFC3339Nano)
	if _, err := s.db.Exec("INSERT INTO users VALUES(?,'child',?)", child, now); err != nil {
		t.Fatal(err)
	}
	if _, err := s.db.Exec("INSERT INTO families VALUES('previous-family',?,'')", now); err != nil {
		t.Fatal(err)
	}
	if _, err := s.db.Exec("INSERT INTO demo_device_accounts VALUES(?,?)", hashed(device), child); err != nil {
		t.Fatal(err)
	}
	resume := map[string]string{"device_credential": device}
	w := postJSON(t, s, "/v1/sessions/child", "", resume)
	if w.Code != http.StatusNotFound {
		t.Fatalf("unlinked demo device: %d %s", w.Code, w.Body)
	}
	if _, err := s.db.Exec("INSERT INTO family_members VALUES('previous-family',?,'child')", child); err != nil {
		t.Fatal(err)
	}
	w = postJSON(t, s, "/v1/sessions/child", "", resume)
	var session sessionResponse
	if err := json.Unmarshal(w.Body.Bytes(), &session); w.Code != 200 || err != nil || session.User.ID != child {
		t.Fatalf("previously linked child resume: %d %s (%v)", w.Code, w.Body, err)
	}
}
