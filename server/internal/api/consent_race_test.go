package api

import (
	"bytes"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"
)

// The requests overlap, so either may commit first. Only the result of an
// upload started after revocation completes has a predetermined outcome.
func TestHTTPConcurrentUploadAndConsentRevocation(t *testing.T) {
	s, err := New(Config{DatabasePath: t.TempDir() + "/db.sqlite3", DemoCode: "secret"})
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { s.Close() })
	_, _, child := testFamily(t, s)
	server := httptest.NewServer(s)
	t.Cleanup(server.Close)
	client := &http.Client{Timeout: 5 * time.Second}

	type response struct {
		status int
		body   []byte
		err    error
	}
	call := func(method, path string, payload any) response {
		body, err := json.Marshal(payload)
		if err != nil {
			return response{err: err}
		}
		req, err := http.NewRequest(method, server.URL+path, bytes.NewReader(body))
		if err != nil {
			return response{err: err}
		}
		req.Header.Set("Authorization", "Bearer "+child)
		req.Header.Set("Content-Type", "application/json")
		res, err := client.Do(req)
		if err != nil {
			return response{err: err}
		}
		defer res.Body.Close()
		data, err := io.ReadAll(res.Body)
		return response{status: res.StatusCode, body: data, err: err}
	}
	consent := func(enabled bool) map[string]any {
		return map[string]any{"version": "v1", "scopes": []string{"usage"}, "enabled": enabled}
	}
	assertRevoked := func(res response) {
		t.Helper()
		var body struct {
			Error struct {
				Code string `json:"code"`
			} `json:"error"`
		}
		if res.err != nil || res.status != http.StatusForbidden || json.Unmarshal(res.body, &body) != nil || body.Error.Code != "CONSENT_REQUIRED" {
			t.Fatalf("revoked upload: status=%d body=%s error=%v", res.status, res.body, res.err)
		}
	}

	for i := 0; i < 20; i++ {
		if res := call(http.MethodPut, "/v1/me/consent", consent(true)); res.err != nil || res.status != http.StatusOK {
			t.Fatalf("enable consent: status=%d body=%s error=%v", res.status, res.body, res.err)
		}
		batch := sampleBatch(fmt.Sprintf("concurrent-%d", i), 1000)
		start := make(chan struct{})
		uploads, revocations := make(chan response, 1), make(chan response, 1)
		go func() { <-start; uploads <- call(http.MethodPost, "/v1/activity/batches", batch) }()
		go func() { <-start; revocations <- call(http.MethodPut, "/v1/me/consent", consent(false)) }()
		close(start)
		upload, revoked := <-uploads, <-revocations
		if revoked.err != nil || revoked.status != http.StatusOK {
			t.Fatalf("revoke: status=%d body=%s error=%v", revoked.status, revoked.body, revoked.err)
		}
		if upload.err != nil {
			t.Fatalf("concurrent upload: %v", upload.err)
		}
		if upload.status == http.StatusForbidden {
			assertRevoked(upload)
		} else if upload.status != http.StatusOK {
			t.Fatalf("concurrent upload: status=%d body=%s", upload.status, upload.body)
		}
		// Both a retry and a new batch must be rejected once revocation succeeds.
		assertRevoked(call(http.MethodPost, "/v1/activity/batches", batch))
		assertRevoked(call(http.MethodPost, "/v1/activity/batches", sampleBatch(fmt.Sprintf("after-%d", i), 1000)))
	}
}
