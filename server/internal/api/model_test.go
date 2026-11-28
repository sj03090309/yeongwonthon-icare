package api

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync/atomic"
	"testing"
	"time"

	"google.golang.org/genai"
)

type roundTripFunc func(*http.Request) (*http.Response, error)

func (f roundTripFunc) RoundTrip(r *http.Request) (*http.Response, error) { return f(r) }

func TestGeminiSDKRequestsStructuredJSONAndRetries(t *testing.T) {
	calls := 0
	transport := roundTripFunc(func(r *http.Request) (*http.Response, error) {
		calls++
		body, err := io.ReadAll(r.Body)
		if err != nil {
			t.Fatal(err)
		}
		var request map[string]any
		if err = json.Unmarshal(body, &request); err != nil {
			t.Fatal(err)
		}
		config, ok := request["generationConfig"].(map[string]any)
		if !ok || config["responseMimeType"] != "application/json" || config["responseJsonSchema"] == nil {
			t.Fatalf("missing structured output config: %s", body)
		}
		status := 200
		response := `{"candidates":[{"content":{"role":"model","parts":[{"text":"{\"interests\":[],\"actions\":[],\"relatedTopics\":[],\"limits\":[]}"}]}}]}`
		if calls == 1 {
			status = 503
			response = `{"error":{"message":"temporary"}}`
		}
		return &http.Response{StatusCode: status, Header: http.Header{"Content-Type": []string{"application/json"}}, Body: io.NopCloser(strings.NewReader(response)), Request: r}, nil
	})
	client, err := genai.NewClient(context.Background(), &genai.ClientConfig{APIKey: "not-a-real-key", Backend: genai.BackendGeminiAPI, HTTPClient: &http.Client{Transport: transport}})
	if err != nil {
		t.Fatal(err)
	}
	g := &GeminiAnalyzer{Client: client, Model: "test-model"}
	output, err := g.Analyze(context.Background(), ModelInput{Candidates: []string{"게임"}, Observations: []ModelObservation{}})
	if err != nil || calls != 2 || output.Interests == nil || output.Actions == nil {
		t.Fatalf("calls=%d output=%+v err=%v", calls, output, err)
	}
}

func TestAutomaticReportThroughGeminiSDK(t *testing.T) {
	requests := make(chan []byte, 1)
	transport := roundTripFunc(func(r *http.Request) (*http.Response, error) {
		body, err := io.ReadAll(r.Body)
		if err != nil {
			return nil, err
		}
		select {
		case requests <- body:
		default:
		}
		modelText, err := json.Marshal(ModelOutput{Interests: []ModelInterest{{Keyword: "게임", Category: "게임", EvidenceIDs: []string{"e1"}, Description: "게임 이용이 관측되었습니다."}}, Actions: []ModelAction{{Kind: "conversation", Title: "함께 이야기를 나눠 보세요.", EvidenceIDs: []string{"e1"}}}, RelatedTopics: []string{"게임"}, Limits: []string{}})
		if err != nil {
			return nil, err
		}
		response, err := json.Marshal(map[string]any{"candidates": []any{map[string]any{"content": map[string]any{"role": "model", "parts": []any{map[string]string{"text": string(modelText)}}}}}})
		if err != nil {
			return nil, err
		}
		return &http.Response{StatusCode: 200, Header: http.Header{"Content-Type": []string{"application/json"}}, Body: io.NopCloser(strings.NewReader(string(response))), Request: r}, nil
	})
	client, err := genai.NewClient(context.Background(), &genai.ClientConfig{APIKey: "not-a-real-key", Backend: genai.BackendGeminiAPI, HTTPClient: &http.Client{Transport: transport}})
	if err != nil {
		t.Fatal(err)
	}
	s, err := New(Config{DatabasePath: t.TempDir() + "/db.sqlite3", DemoCode: "secret", Analyzer: &GeminiAnalyzer{Client: client, Model: "test-model"}, ModelName: "test-model"})
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { s.Close() })
	parent, childID, child := testFamily(t, s)
	input := sampleBatch("sdk-integration", 1000)
	rows := input["usage"].([]map[string]any)
	rows[0]["appKey"], rows[0]["id"] = "private-app-id", "private-evidence-id"
	if w := postJSON(t, s, "/v1/activity/batches", child, input); w.Code != 200 {
		t.Fatal(w.Body)
	}
	s.jobs.Wait()
	var request []byte
	select {
	case request = <-requests:
	default:
		t.Fatal("Gemini SDK was not called")
	}
	for _, value := range []string{"private-app-id", "private-evidence-id", childID, child, parent} {
		if strings.Contains(string(request), value) {
			t.Fatalf("private identifier in Gemini request: %q", value)
		}
	}
	var wire struct {
		Contents []struct {
			Parts []struct {
				Text string `json:"text"`
			} `json:"parts"`
		} `json:"contents"`
	}
	if err := json.Unmarshal(request, &wire); err != nil || len(wire.Contents) != 1 || len(wire.Contents[0].Parts) != 1 {
		t.Fatalf("SDK request body: %s (%v)", request, err)
	}
	var sent ModelInput
	if err := json.Unmarshal([]byte(wire.Contents[0].Parts[0].Text), &sent); err != nil || len(sent.Observations) != 1 || sent.Observations[0].EvidenceID != "e1" || sent.Observations[0].Topic != "게임" || sent.Situation != "insufficient_baseline" {
		t.Fatalf("SDK model input: %+v (%v)", sent, err)
	}
	w := callJSON(t, s, http.MethodGet, "/v1/children/"+childID+"/reports/latest?source=synthetic", parent, nil)
	var result report
	if err := json.Unmarshal(w.Body.Bytes(), &result); err != nil || w.Code != 200 || result.ModelStatus != "ready" || result.AnalysisMode != "model" || len(result.Interests) != 1 || result.Interests[0].Description != "게임 이용이 관측되었습니다." || len(result.Actions) != 1 {
		t.Fatalf("SDK report: %d %s (%v)", w.Code, w.Body, err)
	}
}

type retryModel struct{ calls int }

func (m *retryModel) Analyze(_ context.Context, in ModelInput) (ModelOutput, error) {
	m.calls++
	if m.calls == 1 {
		return ModelOutput{}, errors.New("temporary failure")
	}
	return ModelOutput{Interests: []ModelInterest{{Keyword: "게임", Category: "게임", EvidenceIDs: []string{"e1"}, Description: "이용 관측"}}, Actions: []ModelAction{}, RelatedTopics: []string{"게임"}, Limits: []string{}}, nil
}

type blockingModel struct {
	started chan struct{}
	release chan struct{}
}

func (m *blockingModel) Analyze(ctx context.Context, in ModelInput) (ModelOutput, error) {
	close(m.started)
	select {
	case <-m.release:
	case <-ctx.Done():
		return ModelOutput{}, ctx.Err()
	}
	return ModelOutput{Interests: []ModelInterest{{Keyword: "게임", Category: "게임", EvidenceIDs: []string{"e1"}, Description: "이용 관측"}}, Actions: []ModelAction{}, RelatedTopics: []string{"게임"}, Limits: []string{}}, nil
}

func TestConsentRevocationDuringModelCallPreventsReportStorage(t *testing.T) {
	m := &blockingModel{started: make(chan struct{}), release: make(chan struct{})}
	s, err := New(Config{DatabasePath: t.TempDir() + "/db.sqlite3", DemoCode: "secret", Analyzer: m})
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { s.Close() })
	_, _, child := testFamily(t, s)
	if w := postJSON(t, s, "/v1/activity/batches", child, sampleBatch("one", 1000)); w.Code != 200 {
		t.Fatal(w.Body)
	}
	select {
	case <-m.started:
	case <-time.After(3 * time.Second):
		t.Fatal("model did not start")
	}
	if w := callJSON(t, s, http.MethodPut, "/v1/me/consent", child, map[string]any{"version": "v1", "scopes": []string{"usage"}, "enabled": false}); w.Code != 200 {
		t.Fatalf("revoke blocked: %d %s", w.Code, w.Body)
	}
	close(m.release)
	deadline := time.Now().Add(3 * time.Second)
	for time.Now().Before(deadline) {
		var status string
		err := s.db.QueryRow("SELECT status FROM report_jobs").Scan(&status)
		if err == nil && status == "error" {
			var count int
			if err = s.db.QueryRow("SELECT count(*) FROM reports").Scan(&count); err != nil || count != 0 {
				t.Fatalf("report persisted: %d %v", count, err)
			}
			return
		}
		time.Sleep(10 * time.Millisecond)
	}
	t.Fatal("background job did not stop after revocation")
}

func TestParentSuspensionDuringModelCallPreventsReportStorage(t *testing.T) {
	m := &blockingModel{started: make(chan struct{}), release: make(chan struct{})}
	s, err := New(Config{DatabasePath: t.TempDir() + "/db.sqlite3", DemoCode: "secret", Analyzer: m})
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { s.Close() })
	parent, _, child := testFamily(t, s)
	var parentID string
	if err := s.db.QueryRow("SELECT user_id FROM sessions WHERE token_hash=?", hashed(parent)).Scan(&parentID); err != nil {
		t.Fatal(err)
	}
	if w := postJSON(t, s, "/v1/activity/batches", child, sampleBatch("one", 1000)); w.Code != 200 {
		t.Fatal(w.Body)
	}
	select {
	case <-m.started:
	case <-time.After(3 * time.Second):
		t.Fatal("model did not start")
	}
	if _, err := s.db.Exec("INSERT INTO member_state(user_id,status,revision) VALUES(?,'suspended',1)", parentID); err != nil {
		t.Fatal(err)
	}
	close(m.release)
	s.jobs.Wait()
	var count int
	if err := s.db.QueryRow("SELECT count(*) FROM reports").Scan(&count); err != nil || count != 0 {
		t.Fatalf("report stored after suspension: %d (%v)", count, err)
	}
}

func TestRevokedSessionDuringModelCallCannotReceiveReport(t *testing.T) {
	s, err := New(Config{DatabasePath: t.TempDir() + "/db.sqlite3", DemoCode: "secret"})
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { s.Close() })
	parent, childID, child := testFamily(t, s)
	if w := postJSON(t, s, "/v1/activity/batches", child, sampleBatch("one", 1000)); w.Code != 200 {
		t.Fatal(w.Body)
	}
	s.jobs.Wait()
	m := &blockingModel{started: make(chan struct{}), release: make(chan struct{})}
	s.config.Analyzer = m
	day := time.Now().UTC()
	payload := map[string]any{"source": "synthetic", "period": map[string]string{"from": day.AddDate(0, 0, -6).Format("2006-01-02"), "to": day.Format("2006-01-02")}}
	response := make(chan *httptest.ResponseRecorder, 1)
	go func() { response <- postJSON(t, s, "/v1/children/"+childID+"/reports", parent, payload) }()
	select {
	case <-m.started:
	case <-time.After(3 * time.Second):
		t.Fatal("model did not start")
	}
	if _, err := s.db.Exec("UPDATE sessions SET revoked_at=? WHERE token_hash=?", time.Now().UTC().Format(time.RFC3339Nano), hashed(parent)); err != nil {
		t.Fatal(err)
	}
	close(m.release)
	select {
	case w := <-response:
		if w.Code != 401 {
			t.Fatalf("revoked session got report: %d %s", w.Code, w.Body)
		}
	case <-time.After(3 * time.Second):
		t.Fatal("request did not finish")
	}
}

type fakeModel struct {
	inputs []ModelInput
	err    error
}

func (m *fakeModel) Analyze(_ context.Context, in ModelInput) (ModelOutput, error) {
	m.inputs = append(m.inputs, in)
	if m.err != nil {
		return ModelOutput{}, m.err
	}
	return ModelOutput{Interests: []ModelInterest{{Keyword: "게임", Category: "게임", EvidenceIDs: []string{"e1"}, Description: "게임 이용이 관측되었습니다."}, {Keyword: "invented", Category: "게임", EvidenceIDs: []string{"e1"}, Description: "invalid"}}, Actions: []ModelAction{{Kind: "conversation", Title: "함께 이야기를 나눠 보세요.", EvidenceIDs: []string{"e1"}}}, RelatedTopics: []string{"게임", "invented"}, Limits: []string{"관찰 범위가 제한됩니다."}}, nil
}

func TestModelReceivesOnlySanitizedAggregates(t *testing.T) {
	m := &fakeModel{}
	s, err := New(Config{DatabasePath: t.TempDir() + "/db.sqlite3", DemoCode: "secret", Analyzer: m})
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { s.Close() })
	parent, childID, child := testFamily(t, s)
	input := sampleBatch("one", 1000)
	rows := input["usage"].([]map[string]any)
	rows[0]["appKey"] = "private-app"
	rows[0]["id"] = "private-row"
	if w := postJSON(t, s, "/v1/activity/batches", child, input); w.Code != 200 {
		t.Fatal(w.Body)
	}
	day := time.Now().UTC()
	payload := map[string]any{"source": "synthetic", "period": map[string]string{"from": day.AddDate(0, 0, -6).Format("2006-01-02"), "to": day.Format("2006-01-02")}}
	w := postJSON(t, s, fmt.Sprintf("/v1/children/%s/reports", childID), parent, payload)
	var result report
	if err := json.Unmarshal(w.Body.Bytes(), &result); err != nil || w.Code != 200 || result.AnalysisMode != "model" || result.ModelStatus != "ready" || len(result.Interests) != 1 || result.Interests[0].Keyword != "게임" || result.Interests[0].EvidenceIDs[0] != "private-row" || len(result.RelatedTopics) != 1 {
		t.Fatalf("report: %d %s %v", w.Code, w.Body, err)
	}
	data, _ := json.Marshal(m.inputs)
	if strings.Contains(string(data), "private-app") || strings.Contains(string(data), "private-row") || strings.Contains(string(data), childID) {
		t.Fatalf("sensitive data sent to model: %s", data)
	}
}

func TestZeroUsageDoesNotInventModelInterests(t *testing.T) {
	m := &fakeModel{}
	s, err := New(Config{DatabasePath: t.TempDir() + "/db.sqlite3", DemoCode: "secret", Analyzer: m})
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { s.Close() })
	parent, childID, child := testFamily(t, s)
	if w := postJSON(t, s, "/v1/activity/batches", child, sampleBatch("empty", 0)); w.Code != 200 {
		t.Fatal(w.Body)
	}
	day := time.Now().UTC()
	payload := map[string]any{"source": "synthetic", "period": map[string]string{"from": day.AddDate(0, 0, -6).Format("2006-01-02"), "to": day.Format("2006-01-02")}}
	w := postJSON(t, s, fmt.Sprintf("/v1/children/%s/reports", childID), parent, payload)
	var result report
	if err := json.Unmarshal(w.Body.Bytes(), &result); err != nil || w.Code != 200 || len(result.Interests) != 0 || len(result.Actions) != 0 {
		t.Fatalf("zero usage: %d %s %v", w.Code, w.Body, err)
	}
	if len(m.inputs) != 0 {
		t.Fatal("model was called without usage signals")
	}
}

func TestFailedModelReportCanBeRetried(t *testing.T) {
	m := &retryModel{}
	s, err := New(Config{DatabasePath: t.TempDir() + "/db.sqlite3", DemoCode: "secret", Analyzer: m})
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { s.Close() })
	parent, childID, child := testFamily(t, s)
	if w := postJSON(t, s, "/v1/activity/batches", child, sampleBatch("one", 1000)); w.Code != 200 {
		t.Fatal(w.Body)
	}
	path := fmt.Sprintf("/v1/children/%s/reports", childID)
	deadline := time.Now().Add(3 * time.Second)
	for time.Now().Before(deadline) {
		w := callJSON(t, s, http.MethodGet, path+"/latest?source=synthetic", parent, nil)
		var result report
		_ = json.Unmarshal(w.Body.Bytes(), &result)
		if result.ModelStatus == "error" {
			break
		}
		time.Sleep(10 * time.Millisecond)
	}
	day := time.Now().UTC()
	payload := map[string]any{"source": "synthetic", "period": map[string]string{"from": day.AddDate(0, 0, -6).Format("2006-01-02"), "to": day.Format("2006-01-02")}}
	w := postJSON(t, s, path, parent, payload)
	var result report
	if err := json.Unmarshal(w.Body.Bytes(), &result); err != nil || w.Code != 200 || result.ModelStatus != "ready" {
		t.Fatalf("retry: %d %s %v", w.Code, w.Body, err)
	}
}

func TestRateLimitPreservesPreviousModelReport(t *testing.T) {
	m := &fakeModel{}
	s, err := New(Config{DatabasePath: t.TempDir() + "/db.sqlite3", DemoCode: "secret", Analyzer: m})
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { s.Close() })
	parent, childID, child := testFamily(t, s)
	batch := sampleBatch("first", 1000)
	if w := postJSON(t, s, "/v1/activity/batches", child, batch); w.Code != 200 {
		t.Fatal(w.Body)
	}
	s.jobs.Wait()
	path := "/v1/children/" + childID + "/reports/latest?source=synthetic"
	w := callJSON(t, s, http.MethodGet, path, parent, nil)
	var previous report
	if err := json.Unmarshal(w.Body.Bytes(), &previous); err != nil || w.Code != 200 || previous.ModelStatus != "ready" {
		t.Fatalf("initial report: %d %s (%v)", w.Code, w.Body, err)
	}
	var family string
	if err := s.db.QueryRow("SELECT family_id FROM family_members WHERE user_id=?", childID).Scan(&family); err != nil {
		t.Fatal(err)
	}
	for i := 0; i < 3; i++ {
		if _, err := s.db.Exec("INSERT INTO model_calls VALUES(?,?)", family, time.Now().UTC().Format(time.RFC3339Nano)); err != nil {
			t.Fatal(err)
		}
	}
	batch["batchId"] = "changed"
	batch["usage"].([]map[string]any)[0]["durationMs"] = 2000
	if w = postJSON(t, s, "/v1/activity/batches", child, batch); w.Code != 200 {
		t.Fatal(w.Body)
	}
	s.jobs.Wait()
	w = callJSON(t, s, http.MethodGet, path, parent, nil)
	var result report
	if err := json.Unmarshal(w.Body.Bytes(), &result); err != nil || w.Code != 200 || result.ModelStatus != "rate_limited" || !result.Stale || result.GeneratedAt != previous.GeneratedAt || result.AnalysisMode != "model" {
		t.Fatalf("rate-limited report: %d %s (%v)", w.Code, w.Body, err)
	}
	if len(m.inputs) != 1 {
		t.Fatalf("model called despite limit: %d", len(m.inputs))
	}
	var outcome string
	if err := s.db.QueryRow("SELECT outcome FROM ops_events WHERE kind='report' AND source='synthetic' ORDER BY id DESC LIMIT 1").Scan(&outcome); err != nil || outcome != "limited" {
		t.Fatalf("operator report outcome: %q (%v)", outcome, err)
	}
}

func TestUnchangedUploadRetriesAfterRateLimitExpires(t *testing.T) {
	m := &fakeModel{}
	s, err := New(Config{DatabasePath: t.TempDir() + "/db.sqlite3", DemoCode: "secret", Analyzer: m})
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { s.Close() })
	parent, childID, child := testFamily(t, s)
	var family string
	if err := s.db.QueryRow("SELECT family_id FROM family_members WHERE user_id=?", childID).Scan(&family); err != nil {
		t.Fatal(err)
	}
	for i := 0; i < 4; i++ {
		if _, err := s.db.Exec("INSERT INTO model_calls VALUES(?,?)", family, time.Now().UTC().Format(time.RFC3339Nano)); err != nil {
			t.Fatal(err)
		}
	}
	batch := sampleBatch("limited", 1000)
	if w := postJSON(t, s, "/v1/activity/batches", child, batch); w.Code != 200 {
		t.Fatal(w.Body)
	}
	s.jobs.Wait()
	path := "/v1/children/" + childID + "/reports/latest?source=synthetic"
	w := callJSON(t, s, http.MethodGet, path, parent, nil)
	var result report
	if err := json.Unmarshal(w.Body.Bytes(), &result); err != nil || result.ModelStatus != "rate_limited" {
		t.Fatalf("expected limit: %s (%v)", w.Body, err)
	}
	if _, err := s.db.Exec("UPDATE model_calls SET called_at=? WHERE family_id=?", "2000-01-01T00:00:00Z", family); err != nil {
		t.Fatal(err)
	}
	batch["batchId"] = "retry"
	if w := postJSON(t, s, "/v1/activity/batches", child, batch); w.Code != 200 {
		t.Fatal(w.Body)
	}
	s.jobs.Wait()
	w = callJSON(t, s, http.MethodGet, path, parent, nil)
	if err := json.Unmarshal(w.Body.Bytes(), &result); err != nil || result.ModelStatus != "ready" || result.AnalysisMode != "model" {
		t.Fatalf("model was not retried: %s (%v)", w.Body, err)
	}
}

func TestIncompleteModelOutputIsRejected(t *testing.T) {
	result := report{Limits: []string{}}
	if _, err := enrichReport(result, nil, ModelOutput{}); err == nil {
		t.Fatal("missing required model fields were accepted")
	}
}

func TestInvalidModelActionsKeepRuleBasedConversation(t *testing.T) {
	duration := int64(1000)
	rows := []usageRow{{ID: "u1", LocalDate: "2026-11-28", Category: "game", DurationMs: &duration}}
	base := buildReport(rows, nil, "synthetic", time.Date(2026, 11, 28, 0, 0, 0, 0, time.UTC))
	result, err := enrichReport(base, rows, ModelOutput{Interests: []ModelInterest{}, Actions: []ModelAction{{Kind: "conversation", Title: "없는 근거", EvidenceIDs: []string{"invented"}}}, RelatedTopics: []string{}, Limits: []string{}})
	if err != nil || len(result.Actions) != 1 {
		t.Fatalf("fallback action: %+v (%v)", result.Actions, err)
	}
	action := result.Actions[0].(map[string]any)
	ids := action["evidenceIds"].([]string)
	if action["kind"] != "conversation" || len(ids) != 1 || ids[0] != "u1" {
		t.Fatalf("fallback evidence: %+v", action)
	}
}

func TestUnchangedSnapshotDoesNotTriggerAnotherModelCall(t *testing.T) {
	m := &fakeModel{}
	s, err := New(Config{DatabasePath: t.TempDir() + "/db.sqlite3", DemoCode: "secret", Analyzer: m})
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { s.Close() })
	_, childID, child := testFamily(t, s)
	first := sampleBatch("first", 1000)
	if w := postJSON(t, s, "/v1/activity/batches", child, first); w.Code != 200 {
		t.Fatal(w.Body)
	}
	deadline := time.Now().Add(3 * time.Second)
	for {
		var count int
		if err := s.db.QueryRow("SELECT count(*) FROM report_jobs WHERE child_id=?", childID).Scan(&count); err != nil {
			t.Fatal(err)
		}
		if count == 0 {
			break
		}
		if time.Now().After(deadline) {
			t.Fatal("initial report did not finish")
		}
		time.Sleep(10 * time.Millisecond)
	}
	first["batchId"] = "second"
	period := first["period"].(map[string]any)
	end, err := time.Parse(time.RFC3339, period["to"].(string))
	if err != nil {
		t.Fatal(err)
	}
	period["to"] = end.Add(10 * time.Second).Format(time.RFC3339)
	w := postJSON(t, s, "/v1/activity/batches", child, first)
	var response struct {
		ReportStatus string `json:"reportStatus"`
	}
	if err := json.Unmarshal(w.Body.Bytes(), &response); err != nil || w.Code != 200 || response.ReportStatus != "ready" {
		t.Fatalf("unchanged snapshot: %d %s %v", w.Code, w.Body, err)
	}
	var calls int
	if err := s.db.QueryRow("SELECT count(*) FROM model_calls").Scan(&calls); err != nil || calls != 1 {
		t.Fatalf("model calls=%d, err=%v", calls, err)
	}
	w = postJSON(t, s, "/v1/activity/batches", child, first)
	if err := json.Unmarshal(w.Body.Bytes(), &response); err != nil || w.Code != 200 || response.ReportStatus != "ready" {
		t.Fatalf("duplicate report status: %d %s %v", w.Code, w.Body, err)
	}
}

func TestKnownPublicAppCanProduceSpecificTopic(t *testing.T) {
	duration := int64(3600000)
	rows := []usageRow{{ID: "u1", AppKey: "com.mojang.minecraftpe", Category: "game", DurationMs: &duration}}
	input := modelInput(rows, time.Now(), "insufficient_baseline", nil)
	if len(input.Candidates) != 1 || input.Candidates[0] != "마인크래프트" {
		t.Fatalf("candidates: %+v", input.Candidates)
	}
	base := buildReport(rows, nil, "synthetic", time.Now().UTC())
	output := ModelOutput{Interests: []ModelInterest{{Keyword: "마인크래프트", Category: "게임", EvidenceIDs: []string{"e1"}, Description: "마인크래프트 이용이 관측되었습니다."}}, Actions: []ModelAction{}, RelatedTopics: []string{"마인크래프트"}, Limits: []string{}}
	result, err := enrichReport(base, rows, output)
	if err != nil || len(result.Interests) != 1 || result.Interests[0].Keyword != "마인크래프트" || result.Interests[0].Score != 100 {
		t.Fatalf("result=%+v err=%v", result, err)
	}
}

func TestModelInputContainsAnonymizedTimingAndSituation(t *testing.T) {
	end := time.Date(2026, 11, 28, 0, 0, 0, 0, time.UTC)
	duration := int64(1000)
	rows := []usageRow{{ID: "private-row", AppKey: "private-app", Category: "game", LocalDate: "2026-11-26", Quality: "private-quality", DurationMs: &duration}}
	input := modelInput(rows, end, "insufficient_baseline", nil)
	raw, err := json.Marshal(input)
	if err != nil {
		t.Fatal(err)
	}
	var payload struct {
		Situation    string `json:"situation"`
		Observations []struct {
			DayOffset int    `json:"dayOffset"`
			Quality   string `json:"quality"`
		} `json:"observations"`
	}
	if err = json.Unmarshal(raw, &payload); err != nil || payload.Situation != "insufficient_baseline" || len(payload.Observations) != 1 || payload.Observations[0].DayOffset != -2 || payload.Observations[0].Quality != "unknown" {
		t.Fatalf("model input: %s (%v)", raw, err)
	}
	for _, private := range []string{"private-row", "private-app", "private-quality", "2026-11-26"} {
		if strings.Contains(string(raw), private) {
			t.Fatalf("private data in model input: %s", raw)
		}
	}
}

func TestModelInputIncludesOnlyAvailableComparisonAggregates(t *testing.T) {
	end := time.Date(2026, 11, 28, 0, 0, 0, 0, time.UTC)
	base, today, night := int64(3600000), int64(7200000), int64(0)
	rows := []usageRow{}
	for i := 7; i >= 0; i-- {
		duration := &base
		if i == 0 {
			duration = &today
		}
		rows = append(rows, usageRow{ID: fmt.Sprintf("private-%d", i), LocalDate: end.AddDate(0, 0, -i).Format("2006-01-02"), Category: "game", DurationMs: duration, NightDurationMs: &night, TimeBands: map[string]int64{"morning": *duration}, Quality: "complete", fullDay: true, timeZone: "UTC"})
	}
	result := buildReport(rows[1:], rows, "synthetic", end)
	data, err := json.Marshal(modelInput(rows[1:], end, result.Situation["kind"].(string), result.modelComparison))
	if err != nil {
		t.Fatal(err)
	}
	var payload struct {
		Comparison *struct {
			CurrentDurationMs  int64   `json:"currentDurationMs"`
			BaselineDurationMs float64 `json:"baselineDurationMs"`
		} `json:"comparison"`
	}
	if err := json.Unmarshal(data, &payload); err != nil || payload.Comparison == nil || payload.Comparison.CurrentDurationMs != today || payload.Comparison.BaselineDurationMs != float64(base) {
		t.Fatalf("comparison input: %s (%v)", data, err)
	}
	if strings.Contains(string(data), "private-") {
		t.Fatalf("private evidence exposed: %s", data)
	}
	rows[0].fullDay = false
	incomplete := buildReport(rows[1:], rows, "synthetic", end)
	data, err = json.Marshal(modelInput(rows[1:], end, incomplete.Situation["kind"].(string), incomplete.modelComparison))
	if err != nil || strings.Contains(string(data), `"comparison"`) {
		t.Fatalf("incomplete baseline leaked comparison: %s (%v)", data, err)
	}
}

func TestModelEnrichmentKeepsServerTopicRanking(t *testing.T) {
	duration := int64(1000)
	rows := []usageRow{
		{ID: "a", LocalDate: "2026-11-26", AppKey: "private-a", Category: "game", DurationMs: &duration},
		{ID: "b", LocalDate: "2026-11-27", AppKey: "private-b", Category: "game", DurationMs: &duration},
		{ID: "c", LocalDate: "2026-11-27", AppKey: "minecraft", Category: "game", DurationMs: &duration},
	}
	base := buildReport(rows, nil, "synthetic", time.Now())
	if len(base.Interests) != 2 || base.Interests[0].Keyword != "게임" || base.Interests[0].Score != 100 || len(base.Interests[0].EvidenceIDs) != 2 {
		t.Fatalf("server ranking: %+v", base.Interests)
	}
	out := ModelOutput{Interests: []ModelInterest{
		{Keyword: "게임", Category: "게임", EvidenceIDs: []string{"e1"}, Description: "첫 설명"},
		{Keyword: "게임", Category: "게임", EvidenceIDs: []string{"e2"}, Description: "중복 설명"},
	}, Actions: []ModelAction{}, RelatedTopics: []string{}, Limits: []string{}}
	result, err := enrichReport(base, rows, out)
	if err != nil || len(result.Interests) != 2 || result.Interests[0].Keyword != "게임" || result.Interests[0].Score != base.Interests[0].Score || result.Interests[0].Description != "첫 설명" || len(result.Interests[0].EvidenceIDs) != 2 || result.Interests[1].Keyword != "마인크래프트" {
		t.Fatalf("model changed server ranking: %+v (%v)", result.Interests, err)
	}
}

type queuedModel struct {
	calls          atomic.Int32
	latestDuration atomic.Int64
	started        chan struct{}
	release        chan struct{}
}

func (m *queuedModel) Analyze(ctx context.Context, input ModelInput) (ModelOutput, error) {
	if len(input.Observations) == 1 {
		m.latestDuration.Store(input.Observations[0].DurationMs)
	}
	if m.calls.Add(1) == 1 {
		close(m.started)
		select {
		case <-m.release:
		case <-ctx.Done():
			return ModelOutput{}, ctx.Err()
		}
	}
	return ModelOutput{Interests: []ModelInterest{{Keyword: "게임", Category: "게임", EvidenceIDs: []string{"e1"}, Description: "이용 관측"}}, Actions: []ModelAction{}, RelatedTopics: []string{"게임"}, Limits: []string{}}, nil
}

func TestSupersededReportJobsDoNotCallModel(t *testing.T) {
	m := &queuedModel{started: make(chan struct{}), release: make(chan struct{})}
	s, err := New(Config{DatabasePath: t.TempDir() + "/db.sqlite3", DemoCode: "secret", Analyzer: m})
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { s.Close() })
	parent, childID, child := testFamily(t, s)
	if w := postJSON(t, s, "/v1/activity/batches", child, sampleBatch("first", 1000)); w.Code != 200 {
		t.Fatal(w.Body)
	}
	select {
	case <-m.started:
	case <-time.After(3 * time.Second):
		t.Fatal("first model call did not start")
	}
	for _, item := range []struct {
		id       string
		duration int
	}{{"second", 2000}, {"third", 3000}} {
		if w := postJSON(t, s, "/v1/activity/batches", child, sampleBatch(item.id, item.duration)); w.Code != 200 {
			t.Fatalf("upload %s: %s", item.id, w.Body)
		}
	}
	close(m.release)
	deadline := time.Now().Add(3 * time.Second)
	for time.Now().Before(deadline) {
		var jobs int
		if err := s.db.QueryRow("SELECT count(*) FROM report_jobs WHERE child_id=?", childID).Scan(&jobs); err != nil {
			t.Fatal(err)
		}
		if jobs == 0 {
			break
		}
		time.Sleep(10 * time.Millisecond)
	}
	s.jobs.Wait()
	if got := m.calls.Load(); got != 2 {
		t.Fatalf("got %d model calls; superseded job must be skipped", got)
	}
	if got := m.latestDuration.Load(); got != 3000 {
		t.Fatalf("model analyzed stale duration: %d", got)
	}
	w := callJSON(t, s, http.MethodGet, "/v1/children/"+childID+"/reports/latest?source=synthetic", parent, nil)
	var result report
	if err := json.Unmarshal(w.Body.Bytes(), &result); err != nil || w.Code != 200 || result.ModelStatus != "ready" || result.Stale || result.RefreshStatus != "" {
		t.Fatalf("latest report after replacements: %d %s (%v)", w.Code, w.Body, err)
	}
}
