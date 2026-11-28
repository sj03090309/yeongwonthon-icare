package api

import (
	"bytes"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"testing"
)

func postJSON(t *testing.T, s *Server, path, token string, body any) *httptest.ResponseRecorder {
	t.Helper()
	raw, err := json.Marshal(body)
	if err != nil {
		t.Fatal(err)
	}
	req := httptest.NewRequest(http.MethodPost, path, bytes.NewReader(raw))
	if token != "" {
		req.Header.Set("Authorization", "Bearer "+token)
	}
	w := httptest.NewRecorder()
	s.ServeHTTP(w, req)
	return w
}

func TestDemoSessionIsHashedAndExpires(t *testing.T) {
	s, err := New(Config{DatabasePath: t.TempDir() + "/db.sqlite3", DemoCode: "secret"})
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { s.Close() })
	bad := postJSON(t, s, "/v1/sessions/demo", "", map[string]string{"role": "parent", "demo_access_code": "wrong"})
	if bad.Code != 401 {
		t.Fatalf("bad code: %d %s", bad.Code, bad.Body)
	}
	good := postJSON(t, s, "/v1/sessions/demo", "", map[string]string{"role": "parent", "demo_access_code": "secret"})
	if good.Code != 200 {
		t.Fatalf("good code: %d %s", good.Code, good.Body)
	}
	var result struct {
		Token string `json:"token"`
		User  struct {
			ID   string `json:"id"`
			Role string `json:"role"`
		} `json:"user"`
	}
	if err := json.Unmarshal(good.Body.Bytes(), &result); err != nil || result.Token == "" || result.User.Role != "parent" {
		t.Fatalf("bad response: %s %v", good.Body, err)
	}
	hash := sha256.Sum256([]byte(result.Token))
	var stored string
	if err := s.db.QueryRow("SELECT token_hash FROM sessions").Scan(&stored); err != nil || stored != hex.EncodeToString(hash[:]) {
		t.Fatalf("token hash: %s %v", stored, err)
	}
	me := func() *httptest.ResponseRecorder {
		req := httptest.NewRequest(http.MethodGet, "/v1/me", nil)
		req.Header.Set("Authorization", "Bearer "+result.Token)
		w := httptest.NewRecorder()
		s.ServeHTTP(w, req)
		return w
	}
	if w := me(); w.Code != 200 {
		t.Fatalf("me: %d %s", w.Code, w.Body)
	}
	if _, err := s.db.Exec("UPDATE sessions SET expires_at = ?", "2000-01-01T00:00:00Z"); err != nil {
		t.Fatal(err)
	}
	if w := me(); w.Code != 401 {
		t.Fatalf("expired: %d %s", w.Code, w.Body)
	}
}

func TestMalformedTrailingJSONRejected(t *testing.T) {
	s, err := New(Config{DatabasePath: t.TempDir() + "/db.sqlite3", DemoCode: "secret"})
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { s.Close() })
	r := httptest.NewRequest(http.MethodPost, "/v1/sessions/demo", bytes.NewBufferString(`{"role":"parent","demo_access_code":"secret"} garbage`))
	w := httptest.NewRecorder()
	s.ServeHTTP(w, r)
	if w.Code != 422 {
		t.Fatalf("malformed JSON status=%d body=%s", w.Code, w.Body)
	}
}
