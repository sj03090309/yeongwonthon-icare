package api

import (
	"bytes"
	"encoding/json"
	"io"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"
)

func TestHTTPFamilyToReportFlow(t *testing.T) {
	app, err := New(Config{DatabasePath: t.TempDir() + "/db.sqlite3", DemoCode: "integration-secret"})
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { app.Close() })
	server := httptest.NewServer(app)
	t.Cleanup(server.Close)
	client := &http.Client{Timeout: 3 * time.Second}
	call := func(method, path, token string, body any) (int, map[string]any) {
		t.Helper()
		var encoded []byte
		if body != nil {
			encoded, err = json.Marshal(body)
			if err != nil {
				t.Fatal(err)
			}
		}
		req, err := http.NewRequest(method, server.URL+path, bytes.NewReader(encoded))
		if err != nil {
			t.Fatal(err)
		}
		if token != "" {
			req.Header.Set("Authorization", "Bearer "+token)
		}
		if body != nil {
			req.Header.Set("Content-Type", "application/json")
		}
		resp, err := client.Do(req)
		if err != nil {
			t.Fatal(err)
		}
		raw, err := io.ReadAll(resp.Body)
		resp.Body.Close()
		if err != nil {
			t.Fatal(err)
		}
		var result map[string]any
		if err = json.Unmarshal(raw, &result); err != nil {
			t.Fatalf("%s %s: invalid response %q: %v", method, path, raw, err)
		}
		return resp.StatusCode, result
	}
	session := func(role string) (string, string) {
		status, response := call(http.MethodPost, "/v1/sessions/demo", "", map[string]string{"role": role, "demo_access_code": "integration-secret"})
		if status != 200 {
			t.Fatalf("session: %d %v", status, response)
		}
		return response["token"].(string), response["user"].(map[string]any)["id"].(string)
	}
	parent, _ := session("parent")
	child, childID := session("child")
	status, family := call(http.MethodPost, "/v1/families", parent, map[string]any{})
	if status != 200 {
		t.Fatalf("family: %d %v", status, family)
	}
	status, invite := call(http.MethodPost, "/v1/families/"+family["familyId"].(string)+"/invites", parent, nil)
	if status != 200 {
		t.Fatalf("invite: %d %v", status, invite)
	}
	status, joined := call(http.MethodPost, "/v1/families/join", child, map[string]any{"code": invite["code"], "consentVersion": "v1", "scopes": []string{"usage"}})
	if status != 200 {
		t.Fatalf("join: %d %v", status, joined)
	}
	status, me := call(http.MethodGet, "/v1/me", parent, nil)
	children, ok := me["children"].([]any)
	if status != 200 || !ok || len(children) != 1 || children[0].(map[string]any)["id"] != childID {
		t.Fatalf("parent children: %d %v", status, me)
	}
	beforeProfile := time.Now().UnixMilli()
	status, childProfile := call(http.MethodGet, "/v1/me", child, nil)
	serverTime, ok := childProfile["serverTimeUtcMs"].(float64)
	if status != http.StatusOK || !ok || serverTime < float64(beforeProfile) || serverTime > float64(time.Now().UnixMilli()) {
		t.Fatalf("child profile server clock: status %d, time %v", status, childProfile["serverTimeUtcMs"])
	}
	goalPath := "/v1/children/" + childID + "/usage-goals"
	status, saved := call(http.MethodPut, goalPath, parent, map[string]any{"appKey": "game", "dailyLimitMs": 3600000})
	if status != 200 || saved["enforced"] != false {
		t.Fatalf("save goal: %d %v", status, saved)
	}
	status, gotGoals := call(http.MethodGet, goalPath, parent, nil)
	goals, ok := gotGoals["goals"].([]any)
	if status != 200 || !ok || len(goals) != 1 || goals[0].(map[string]any)["dailyLimitMs"] != float64(3600000) {
		t.Fatalf("read goals: %d %v", status, gotGoals)
	}
	status, uploaded := call(http.MethodPost, "/v1/activity/batches", child, sampleBatch("integration-batch", 3600000))
	if status != 200 {
		t.Fatalf("upload: %d %v", status, uploaded)
	}
	path := "/v1/children/" + childID + "/reports/latest?source=synthetic"
	deadline := time.Now().Add(3 * time.Second)
	ready := false
	for time.Now().Before(deadline) {
		status, report := call(http.MethodGet, path, parent, nil)
		if status == 200 && report["status"] == "ready" {
			if report["source"] != "synthetic" || report["analysisMode"] != "rule_based" {
				t.Fatalf("report: %v", report)
			}
			ready = true
			break
		}
		time.Sleep(10 * time.Millisecond)
	}
	if !ready {
		t.Fatal("report was not generated")
	}
	checkError := func(status int, body map[string]any, expectedStatus int, code string) {
		t.Helper()
		failure, ok := body["error"].(map[string]any)
		requestID, hasID := failure["requestId"].(string)
		if status != expectedStatus || !ok || failure["code"] != code || !hasID || requestID == "" {
			t.Fatalf("error response: %d %v", status, body)
		}
	}
	status, response := call(http.MethodGet, path, "", nil)
	checkError(status, response, http.StatusUnauthorized, "UNAUTHENTICATED")
	stranger, _ := session("parent")
	status, response = call(http.MethodGet, path, stranger, nil)
	checkError(status, response, http.StatusForbidden, "FORBIDDEN")
	status, response = call(http.MethodPut, "/v1/me/consent", child, map[string]any{"version": "v1", "scopes": []string{"usage"}, "enabled": false})
	if status != 200 {
		t.Fatalf("revoke: %d %v", status, response)
	}
	status, response = call(http.MethodGet, path, parent, nil)
	checkError(status, response, http.StatusForbidden, "CONSENT_REQUIRED")
	status, response = call(http.MethodGet, goalPath, parent, nil)
	checkError(status, response, http.StatusForbidden, "CONSENT_REQUIRED")
}
