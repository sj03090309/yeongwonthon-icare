package api

import (
	"bytes"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"sync"
	"testing"
)

func consentRequest(s *Server, token, key string, body any) *httptest.ResponseRecorder {
	data, _ := json.Marshal(body)
	r := httptest.NewRequest(http.MethodPut, "/v1/me/consent", bytes.NewReader(data))
	r.Header.Set("Authorization", "Bearer "+token)
	if key != "" {
		r.Header.Set("Idempotency-Key", key)
	}
	w := httptest.NewRecorder()
	s.ServeHTTP(w, r)
	return w
}

func TestConsentRetryCannotUndoRenewedConsentAfterRestart(t *testing.T) {
	path := t.TempDir() + "/db.sqlite3"
	s, err := New(Config{DatabasePath: path, DemoCode: "secret"})
	if err != nil {
		t.Fatal(err)
	}
	_, childID, child := testFamily(t, s)
	revoke := map[string]any{"version": "v1", "scopes": []string{}, "enabled": false}
	enable := map[string]any{"version": "v2", "scopes": []string{"usage"}, "enabled": true}
	if w := consentRequest(s, child, "revoke-1", revoke); w.Code != 200 {
		t.Fatal(w.Body)
	}
	if w := consentRequest(s, child, "", enable); w.Code != 200 {
		t.Fatal(w.Body)
	}
	if err := s.Close(); err != nil {
		t.Fatal(err)
	}
	s, err = New(Config{DatabasePath: path, DemoCode: "secret"})
	if err != nil {
		t.Fatal(err)
	}
	defer s.Close()
	w := consentRequest(s, child, "revoke-1", revoke)
	var reply struct {
		ActiveScopes []string `json:"activeScopes"`
		Duplicate    bool     `json:"duplicate"`
	}
	if err := json.Unmarshal(w.Body.Bytes(), &reply); err != nil || w.Code != 200 || !reply.Duplicate || len(reply.ActiveScopes) != 0 {
		t.Fatalf("retry: %d %s (%v)", w.Code, w.Body, err)
	}
	var enabled bool
	var version string
	if err := s.db.QueryRow("SELECT enabled,version FROM consents WHERE child_id=?", childID).Scan(&enabled, &version); err != nil || !enabled || version != "v2" {
		t.Fatalf("consent changed: enabled=%v version=%s err=%v", enabled, version, err)
	}
	if w := consentRequest(s, child, "revoke-2", revoke); w.Code != 200 {
		t.Fatal(w.Body)
	}
	if err := s.db.QueryRow("SELECT enabled FROM consents WHERE child_id=?", childID).Scan(&enabled); err != nil || enabled {
		t.Fatalf("new revoke not applied: %v %v", enabled, err)
	}
}

func TestConsentIdempotencyIsolationValidationAndConcurrency(t *testing.T) {
	s, err := New(Config{DatabasePath: t.TempDir() + "/db.sqlite3", DemoCode: "secret"})
	if err != nil {
		t.Fatal(err)
	}
	defer s.Close()
	_, _, child := testFamily(t, s)
	_, child2ID, child2 := testFamily(t, s)
	revoke := map[string]any{"version": "v1", "scopes": []string{}, "enabled": false}
	const count = 12
	results := make(chan *httptest.ResponseRecorder, count)
	var wg sync.WaitGroup
	for i := 0; i < count; i++ {
		wg.Add(1)
		go func() { defer wg.Done(); results <- consentRequest(s, child, "same-id", revoke) }()
	}
	wg.Wait()
	close(results)
	first := 0
	for w := range results {
		var reply struct {
			Duplicate bool `json:"duplicate"`
		}
		if err := json.Unmarshal(w.Body.Bytes(), &reply); err != nil || w.Code != 200 {
			t.Fatalf("concurrent: %d %s %v", w.Code, w.Body, err)
		}
		if !reply.Duplicate {
			first++
		}
	}
	if first != 1 {
		t.Fatalf("first applications: %d", first)
	}
	if w := consentRequest(s, child2, "same-id", revoke); w.Code != 200 {
		t.Fatalf("other child: %d %s", w.Code, w.Body)
	}
	var enabled bool
	if err := s.db.QueryRow("SELECT enabled FROM consents WHERE child_id=?", child2ID).Scan(&enabled); err != nil || enabled {
		t.Fatalf("other child not revoked: %v %v", enabled, err)
	}
	if w := consentRequest(s, child, "same-id", map[string]any{"version": "different", "scopes": []string{}, "enabled": false}); w.Code != 409 {
		t.Fatalf("changed payload: %d %s", w.Code, w.Body)
	}
	if w := consentRequest(s, child, "bad key", revoke); w.Code != 422 {
		t.Fatalf("invalid key: %d %s", w.Code, w.Body)
	}
	if w := consentRequest(s, child, "new-key", map[string]any{"version": "v1", "scopes": []string{"usage"}, "enabled": true}); w.Code != 422 {
		t.Fatalf("key on enable: %d %s", w.Code, w.Body)
	}
}

func TestConsentRecordFailureRollsBackRevocation(t *testing.T) {
	s, err := New(Config{DatabasePath: t.TempDir() + "/db.sqlite3", DemoCode: "secret"})
	if err != nil {
		t.Fatal(err)
	}
	defer s.Close()
	_, childID, child := testFamily(t, s)
	if _, err := s.db.Exec(`CREATE TRIGGER reject_consent_request BEFORE INSERT ON consent_requests BEGIN SELECT RAISE(ABORT, 'reject'); END`); err != nil {
		t.Fatal(err)
	}
	w := consentRequest(s, child, "request-1", map[string]any{"version": "v1", "scopes": []string{}, "enabled": false})
	if w.Code != 500 {
		t.Fatalf("unexpected response: %d %s", w.Code, w.Body)
	}
	var enabled bool
	if err := s.db.QueryRow("SELECT enabled FROM consents WHERE child_id=?", childID).Scan(&enabled); err != nil || !enabled {
		t.Fatalf("revocation was not rolled back: %v (%v)", enabled, err)
	}
}
