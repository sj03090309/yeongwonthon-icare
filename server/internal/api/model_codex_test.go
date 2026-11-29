package api

import (
	"context"
	"encoding/json"
	"net/http"
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"testing"
	"time"
)

func writeCodexStub(t *testing.T, script string) string {
	t.Helper()
	if runtime.GOOS == "windows" {
		t.Skip("Codex command fixture uses a POSIX shell")
	}
	path := filepath.Join(t.TempDir(), "codex")
	if err := os.WriteFile(path, []byte("#!/bin/sh\nset -eu\n"+script), 0700); err != nil {
		t.Fatal(err)
	}
	return path
}

func codexFixtureBatch(id string, duration int) map[string]any {
	batch := sampleBatch(id, duration)
	end := time.Now().UTC().Truncate(24 * time.Hour).Add(-12 * time.Hour)
	batch["period"] = map[string]any{"from": end.Add(-time.Hour).Format(time.RFC3339), "to": end.Format(time.RFC3339), "timeZone": "UTC"}
	batch["usage"].([]map[string]any)[0]["localDate"] = end.Format("2006-01-02")
	return batch
}

func TestCodexUsesGenericQuestionsForLiveAndSyntheticReports(t *testing.T) {
	t.Setenv("OPENAI_API_KEY", "private-test-key")
	t.Setenv("CODEX_API_KEY", "private-test-key")
	t.Setenv("ICARE_DEMO_ACCESS_CODE", "private-test-code")
	fixture := writeCodexStub(t, `
test -z "${OPENAI_API_KEY:-}${CODEX_API_KEY:-}${ICARE_DEMO_ACCESS_CODE:-}"
if [ "$1" = login ] && [ "$2" = status ]; then
  echo 'Logged in using ChatGPT' >&2
  exit 0
fi
test "$1" = exec
test ! -d .git
arguments="$*"
for required in --ephemeral --ignore-user-config read-only 'forced_login_method="chatgpt"' 'model_provider="openai"' '--model gpt-6.2-sol' 'model_reasoning_effort="low"'; do
  case "$arguments" in *"$required"*) ;; *) exit 1 ;; esac
done
while [ "$1" != --output-last-message ]; do shift; done
answer="$2"
prompt=$(cat)
case "$prompt" in
  *private-*|*2222222*|*1999999*|*durationMs*|*dayOffset*|*evidenceId*|*candidates*|*YouTube*) exit 1 ;;
esac
for topic in 게임 기타 교육 소셜 영상 인터넷 음악·오디오 사진·이미지 뉴스 지도 생산성 접근성; do
  case "$prompt" in *"$topic"*) ;; *) exit 1 ;; esac
done
cat > "$answer" <<'JSON'
{"게임":"어떤 게임을 같이 해 보고 싶어?","교육":"다음에 어떤 걸 배워 보고 싶어?","기타":"오늘 어떤 일이 기억에 남아?","소셜":"친구와 어떤 이야기를 나누고 싶어?","영상":"우리 같이 어떤 영상을 보고 싶어?","인터넷":"요즘 찾아보고 싶은 게 있어?","음악·오디오":"어떤 음악을 같이 들어 볼까?","사진·이미지":"어떤 사진을 같이 볼까?","뉴스":"요즘 어떤 소식이 궁금해?","지도":"어디에 가 보고 싶어?","생산성":"어떤 일을 함께 해 볼까?","접근성":"어떤 도움이 필요해?"}
JSON
`)
	analyzer, err := NewCodexAnalyzer(fixture, "")
	if err != nil {
		t.Fatal(err)
	}
	s, err := New(Config{DatabasePath: t.TempDir() + "/db.sqlite3", DemoCode: "secret", Analyzer: analyzer, ModelName: "codex-questions-test"})
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { s.Close() })
	parent, childID, child := testFamily(t, s)
	for _, fixture := range []struct {
		source, appKey, category, question string
		duration                           int
	}{
		{"live", "Minecraft", "game", "어떤 게임을 같이 해 보고 싶어?", 2222222},
		{"synthetic", "YouTube", "content", "우리 같이 어떤 영상을 보고 싶어?", 1999999},
	} {
		batch := codexFixtureBatch("private-"+fixture.source, fixture.duration)
		batch["source"] = fixture.source
		row := batch["usage"].([]map[string]any)[0]
		row["id"], row["appKey"], row["category"] = "private-"+fixture.source, fixture.appKey, fixture.category
		if w := postJSON(t, s, "/v1/activity/batches", child, batch); w.Code != http.StatusOK {
			t.Fatal(w.Body)
		}
		s.jobs.Wait()
		w := callJSON(t, s, http.MethodGet, "/v1/children/"+childID+"/reports/latest?source="+fixture.source, parent, nil)
		var result struct {
			Source       string `json:"source"`
			AnalysisMode string `json:"analysisMode"`
			ModelStatus  string `json:"modelStatus"`
			Actions      []struct {
				Title       string   `json:"title"`
				EvidenceIDs []string `json:"evidenceIds"`
			} `json:"actions"`
		}
		if err := json.Unmarshal(w.Body.Bytes(), &result); err != nil || w.Code != http.StatusOK || result.Source != fixture.source || result.AnalysisMode != "model" || result.ModelStatus != "ready" {
			t.Fatalf("%s report: %d %s (%v)", fixture.source, w.Code, w.Body, err)
		}
		if len(result.Actions) != 1 || result.Actions[0].Title != fixture.question || len(result.Actions[0].EvidenceIDs) != 1 || result.Actions[0].EvidenceIDs[0] != "private-"+fixture.source {
			t.Fatalf("question/evidence not matched locally: %+v", result.Actions)
		}
	}
	var modelCalls int
	if err := s.db.QueryRow("SELECT count(*) FROM model_calls").Scan(&modelCalls); err != nil || modelCalls != 1 {
		t.Fatalf("cached question used external quota: %d (%v)", modelCalls, err)
	}
}

func TestCodexRejectsAPIKeyLogin(t *testing.T) {
	path := writeCodexStub(t, `
if [ "$1" = login ] && [ "$2" = status ]; then
  echo 'API key configured - private-masked-key' >&2
  exit 0
fi
exit 1
`)
	analyzer, err := NewCodexAnalyzer(path, "")
	if err != nil {
		t.Fatal(err)
	}
	_, err = analyzer.Analyze(context.Background(), ModelInput{
		primaryTopic: "교육", Observations: []ModelObservation{{Topic: "교육", EvidenceID: "e1"}},
	})
	ready, _ := analyzer.questionState()
	if err == nil || !strings.Contains(err.Error(), "ChatGPT sign-in") || strings.Contains(err.Error(), "private-masked-key") || ready {
		t.Fatalf("API-key login did not fail safely: %v", err)
	}
}

func TestCodexFailureBackoffPreservesFallbackAcrossFamilies(t *testing.T) {
	executable := writeCodexStub(t, `
if [ "$1" = login ] && [ "$2" = status ]; then
  echo 'Logged in using ChatGPT'
  exit 0
fi
test "$1" = exec
printf '.\n' >> "$(dirname "$0")/attempts"
exit 1
`)
	analyzer, err := NewCodexAnalyzer(executable, "")
	if err != nil {
		t.Fatal(err)
	}
	s, err := New(Config{DatabasePath: t.TempDir() + "/db.sqlite3", DemoCode: "secret", Analyzer: analyzer})
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { s.Close() })
	reportWithFallback := func() {
		t.Helper()
		parent, childID, child := testFamily(t, s)
		if w := postJSON(t, s, "/v1/activity/batches", child, codexFixtureBatch("codex-failure", 60000)); w.Code != http.StatusOK {
			t.Fatal(w.Body)
		}
		s.jobs.Wait()
		w := callJSON(t, s, http.MethodGet, "/v1/children/"+childID+"/reports/latest?source=synthetic", parent, nil)
		var result report
		if err := json.Unmarshal(w.Body.Bytes(), &result); err != nil || w.Code != http.StatusOK ||
			result.AnalysisMode != "rule_based" || result.ModelStatus != "error" || len(result.Actions) == 0 {
			t.Fatalf("missing rule-based fallback: %d %s (%v)", w.Code, w.Body, err)
		}
	}
	assertAttempts := func(expected int) {
		t.Helper()
		attempts, err := os.ReadFile(filepath.Join(filepath.Dir(executable), "attempts"))
		if err != nil || strings.Count(string(attempts), "\n") != expected {
			t.Fatalf("CLI attempts = %q, want %d attempts (%v)", attempts, expected, err)
		}
		var reserved int
		if err := s.db.QueryRow("SELECT count(*) FROM model_calls").Scan(&reserved); err != nil || reserved != expected {
			t.Fatalf("quota reservations = %d, want %d (%v)", reserved, expected, err)
		}
	}
	reportWithFallback()
	reportWithFallback()
	assertAttempts(1)
	analyzer.mu.Lock()
	analyzer.retryAfter = time.Now().Add(-time.Second)
	analyzer.mu.Unlock()
	reportWithFallback()
	assertAttempts(2)
}

func TestCodexQuestionsForNewPublicTopicsUseCategory(t *testing.T) {
	a := &CodexAnalyzer{questions: map[string]string{"\uAC8C\uC784": "question?"}}
	input := ModelInput{primaryTopic: "\uB85C\uBE14\uB85D\uC2A4", Observations: []ModelObservation{
		{Topic: "\uB85C\uBE14\uB85D\uC2A4", Category: "\uAC8C\uC784", EvidenceID: "e1"},
	}}
	result, err := a.Analyze(context.Background(), input)
	if err != nil || len(result.Actions) != 1 || result.Actions[0].Title != "question?" || result.Actions[0].EvidenceIDs[0] != "e1" {
		t.Fatalf("category question: %+v %v", result, err)
	}
}
