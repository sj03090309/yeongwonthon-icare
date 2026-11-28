package api

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
)

func TestHealthAndDisabledDemo(t *testing.T) {
	server, err := New(Config{DatabasePath: t.TempDir() + "/test.sqlite3"})
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { server.Close() })
	w := httptest.NewRecorder()
	server.ServeHTTP(w, httptest.NewRequest(http.MethodGet, "/health", nil))
	var body map[string]any
	if err := json.Unmarshal(w.Body.Bytes(), &body); err != nil || w.Code != 200 || body["status"] != "ok" {
		t.Fatalf("health: status=%d body=%s err=%v", w.Code, w.Body, err)
	}
	w = httptest.NewRecorder()
	server.ServeHTTP(w, httptest.NewRequest(http.MethodPost, "/v1/sessions/demo", strings.NewReader(`{"role":"parent","demo_access_code":"x"}`)))
	if w.Code != http.StatusNotFound {
		t.Fatalf("disabled demo: status=%d body=%s", w.Code, w.Body)
	}
}

func TestForeignKeysStayEnabledAfterConnectionIsReopened(t *testing.T) {
	server, err := New(Config{DatabasePath: t.TempDir() + "/test.sqlite3"})
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { server.Close() })
	server.db.SetMaxIdleConns(0)
	var enabled int
	if err := server.db.QueryRow("PRAGMA foreign_keys").Scan(&enabled); err != nil || enabled != 1 {
		t.Fatalf("reopened connection: foreign_keys=%d, err=%v", enabled, err)
	}
	if _, err := server.db.Exec("INSERT INTO sessions VALUES (?, ?, ?, NULL)", "hash", "missing-user", "2099-01-01T00:00:00Z"); err == nil {
		t.Fatal("session with a nonexistent user was accepted")
	}
}

func TestBrowserAccessRequiresExplicitAllowedOrigin(t *testing.T) {
	s, err := New(Config{DatabasePath: t.TempDir() + "/test.sqlite3", AllowedWebOrigin: "http://localhost:3000"})
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { s.Close() })
	preflight := func(origin string) *httptest.ResponseRecorder {
		req := httptest.NewRequest(http.MethodOptions, "/v1/me", nil)
		req.Header.Set("Origin", origin)
		req.Header.Set("Access-Control-Request-Method", "GET")
		req.Header.Set("Access-Control-Request-Headers", "authorization,content-type")
		w := httptest.NewRecorder()
		s.ServeHTTP(w, req)
		return w
	}
	allowed := preflight("http://localhost:3000")
	if allowed.Code != 204 || allowed.Header().Get("Access-Control-Allow-Origin") != "http://localhost:3000" || !strings.Contains(allowed.Header().Get("Access-Control-Allow-Headers"), "Authorization") {
		t.Fatalf("allowed preflight: %d %v", allowed.Code, allowed.Header())
	}
	denied := preflight("http://evil.example")
	if denied.Header().Get("Access-Control-Allow-Origin") != "" {
		t.Fatalf("untrusted origin allowed: %v", denied.Header())
	}
	req := httptest.NewRequest(http.MethodGet, "/health", nil)
	req.Header.Set("Origin", "http://localhost:3000")
	w := httptest.NewRecorder()
	s.ServeHTTP(w, req)
	if w.Code != 200 || w.Header().Get("Access-Control-Allow-Origin") != "http://localhost:3000" {
		t.Fatalf("allowed request: %d %v", w.Code, w.Header())
	}
	req = httptest.NewRequest(http.MethodGet, "/v1/me", nil)
	req.Header.Set("Origin", "http://localhost:3000")
	w = httptest.NewRecorder()
	s.ServeHTTP(w, req)
	if w.Code != http.StatusUnauthorized {
		t.Fatalf("browser origin bypassed authentication: %d", w.Code)
	}
}

func TestBrowserAccessRejectsInvalidOriginConfiguration(t *testing.T) {
	for _, origin := range []string{"*", "null", "https://example.com/path", "https://user@example.com", "https://example.com?x=1"} {
		if s, err := New(Config{DatabasePath: t.TempDir() + "/test.sqlite3", AllowedWebOrigin: origin}); err == nil {
			s.Close()
			t.Fatalf("accepted invalid origin %q", origin)
		}
	}
}

func TestBrowserAccessIsDisabledByDefault(t *testing.T) {
	s, err := New(Config{DatabasePath: t.TempDir() + "/test.sqlite3"})
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { s.Close() })
	req := httptest.NewRequest(http.MethodOptions, "/v1/me", nil)
	req.Header.Set("Origin", "http://localhost:3000")
	req.Header.Set("Access-Control-Request-Method", "GET")
	w := httptest.NewRecorder()
	s.ServeHTTP(w, req)
	if w.Code != http.StatusForbidden || w.Header().Get("Access-Control-Allow-Origin") != "" {
		t.Fatalf("default preflight: %d %v", w.Code, w.Header())
	}
}
