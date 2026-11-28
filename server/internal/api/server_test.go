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
