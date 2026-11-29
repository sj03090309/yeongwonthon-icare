package api

import (
	"encoding/base64"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strconv"
	"testing"
	"time"
)

func TestSupabaseParentSessionUsesTrustedRoleAndStableAccount(t *testing.T) {
	const identity = "76f2339d-93e9-4208-97c8-e966802d9b56"
	const publicKey = "sb_publishable_test"
	expiry := time.Now().UTC().Truncate(time.Second).Add(5 * time.Minute)
	payload := []byte(`{"exp":` + strconv.FormatInt(expiry.Unix(), 10) + `}`)
	tokenPrefix := "header." + base64.RawURLEncoding.EncodeToString(payload) + "."
	fakeAuth := httptest.NewTLSServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodGet || r.URL.Path != "/auth/v1/user" || r.Header.Get("apikey") != publicKey {
			t.Error("unexpected Supabase Auth request")
			w.WriteHeader(http.StatusBadRequest)
			return
		}
		role := "user"
		switch r.Header.Get("Authorization") {
		case "Bearer " + tokenPrefix + "ordinary":
		case "Bearer " + tokenPrefix + "admin":
			role = "admin"
		case "Bearer " + tokenPrefix + "untrusted-metadata":
			role = ""
		default:
			w.WriteHeader(http.StatusUnauthorized)
			return
		}
		writeJSON(w, http.StatusOK, map[string]any{
			"id": identity, "role": "authenticated",
			"app_metadata":  map[string]string{"role": role},
			"user_metadata": map[string]string{"role": "user"},
		})
	}))
	defer fakeAuth.Close()

	s, err := New(Config{
		DatabasePath:           t.TempDir() + "/db.sqlite3",
		SupabaseURL:            fakeAuth.URL,
		SupabasePublishableKey: publicKey,
		SupabaseHTTPClient:     fakeAuth.Client(),
	})
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { s.Close() })
	exchange := func(kind string) *httptest.ResponseRecorder {
		req := httptest.NewRequest(http.MethodPost, "/v1/sessions/supabase", nil)
		req.Header.Set("Authorization", "Bearer "+tokenPrefix+kind)
		w := httptest.NewRecorder()
		s.ServeHTTP(w, req)
		return w
	}
	for kind, status := range map[string]int{
		"admin": http.StatusForbidden, "untrusted-metadata": http.StatusForbidden,
		"denied-by-auth": http.StatusUnauthorized,
	} {
		if w := exchange(kind); w.Code != status {
			t.Fatalf("exchange %s: got status %d, want %d", kind, w.Code, status)
		}
	}

	var firstSession sessionResponse
	w := exchange("ordinary")
	if w.Code != http.StatusOK {
		t.Fatalf("first exchange: %d %s", w.Code, w.Body)
	}
	if err := json.Unmarshal(w.Body.Bytes(), &firstSession); err != nil {
		t.Fatal(err)
	}
	if firstSession.User.ID == "" || firstSession.User.Role != "parent" ||
		firstSession.Token == "" || firstSession.ExpiresAt != expiry.Format(time.RFC3339) {
		t.Fatal("first exchange did not return a time-bounded parent session")
	}
	var secondSession sessionResponse
	w = exchange("ordinary")
	if w.Code != http.StatusOK {
		t.Fatalf("second exchange: %d %s", w.Code, w.Body)
	}
	if err := json.Unmarshal(w.Body.Bytes(), &secondSession); err != nil {
		t.Fatal(err)
	}
	if secondSession.User.ID != firstSession.User.ID || secondSession.Token == firstSession.Token {
		t.Fatal("second exchange did not use the same user and a new token")
	}
	var count int
	if err := s.db.QueryRow("SELECT count(*) FROM users").Scan(&count); err != nil || count != 1 {
		t.Fatalf("provisioned accounts = %d, err = %v", count, err)
	}
	me := callJSON(t, s, http.MethodGet, "/v1/me", firstSession.Token, nil)
	if me.Code != http.StatusOK {
		t.Fatalf("new session could not read service profile: %d %s", me.Code, me.Body)
	}
	if _, err := s.db.Exec("INSERT INTO member_state (user_id, status, revision) VALUES (?, 'suspended', 1)", firstSession.User.ID); err != nil {
		t.Fatal(err)
	}
	if w := exchange("ordinary"); w.Code != http.StatusForbidden {
		t.Fatalf("suspended parent exchange: %d %s", w.Code, w.Body)
	}
	me = callJSON(t, s, http.MethodGet, "/v1/me", firstSession.Token, nil)
	if me.Code != http.StatusUnauthorized {
		t.Fatalf("suspended parent could use issued session: %d", me.Code)
	}
}

func TestSupabaseSessionWithoutConfigIsUnavailable(t *testing.T) {
	s, err := New(Config{DatabasePath: t.TempDir() + "/db.sqlite3"})
	if err != nil {
		t.Fatal(err)
	}
	defer s.Close()
	w := postJSON(t, s, "/v1/sessions/supabase", "unused", nil)
	if w.Code != http.StatusServiceUnavailable {
		t.Fatalf("disabled exchange: got status %d", w.Code)
	}
}
