package main

import (
	"os"
	"strings"
	"testing"

	"github.com/sj03090309/yeongwonthon-icare/server/internal/api"
)

func TestServerDoesNotActivateGeminiFromEnvironment(t *testing.T) {
	t.Setenv("ICARE_AI_PROVIDER", "")
	t.Setenv("GEMINI_API_KEY", "unused")
	t.Setenv("GEMINI_MODEL", "")
	t.Setenv("ICARE_DB_PATH", t.TempDir()+"/db.sqlite3")
	t.Setenv("ICARE_LISTEN_ADDR", "invalid address")
	t.Setenv("ICARE_DEMO_ENABLED", "false")
	err := run()
	if err == nil || strings.Contains(err.Error(), "GEMINI") {
		t.Fatalf("unexpected startup error: %v", err)
	}
}

func TestCodexAnalyzerRequiresOptInAndLoopback(t *testing.T) {
	var config api.Config
	t.Setenv("ICARE_AI_PROVIDER", "")
	if err := configureAnalyzer("0.0.0.0:8000", &config); err != nil || config.Analyzer != nil {
		t.Fatalf("default analyzer: %T (%v)", config.Analyzer, err)
	}
	t.Setenv("ICARE_AI_PROVIDER", "codex")
	if err := configureAnalyzer("0.0.0.0:8000", &config); err == nil || !strings.Contains(err.Error(), "loopback") {
		t.Fatalf("public address was accepted: %v", err)
	}
	execPath, err := os.Executable()
	if err != nil {
		t.Fatal(err)
	}
	t.Setenv("ICARE_CODEX_BIN", execPath)
	for _, test := range []struct{ override, model string }{
		{"", "gpt-6.2-sol"},
		{" test-model ", "test-model"},
	} {
		t.Setenv("ICARE_CODEX_MODEL", test.override)
		if err := configureAnalyzer("[::1]:8000", &config); err != nil {
			t.Fatal(err)
		}
		if analyzer, ok := config.Analyzer.(*api.CodexAnalyzer); !ok ||
			analyzer.Model() != test.model || config.ModelName != "codex-questions-v2/"+test.model {
			t.Fatalf("unexpected analyzer: %T (%q)", config.Analyzer, config.ModelName)
		}
	}
}

func TestListenAddressConfiguration(t *testing.T) {
	t.Setenv("ICARE_LISTEN_ADDR", "")
	if got := listenAddress(); got != "127.0.0.1:8000" {
		t.Fatalf("default address: %q", got)
	}
	t.Setenv("ICARE_LISTEN_ADDR", "0.0.0.0:9000")
	if got := listenAddress(); got != "0.0.0.0:9000" {
		t.Fatalf("configured address: %q", got)
	}
}
