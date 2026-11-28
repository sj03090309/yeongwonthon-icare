package api

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"strings"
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
	if err := json.Unmarshal(w.Body.Bytes(), &result); err != nil || w.Code != 200 || len(result.Interests) != 0 {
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

func TestIncompleteModelOutputIsRejected(t *testing.T) {
	result := report{Limits: []string{}}
	if _, err := enrichReport(result, nil, ModelOutput{}); err == nil {
		t.Fatal("missing required model fields were accepted")
	}
}
