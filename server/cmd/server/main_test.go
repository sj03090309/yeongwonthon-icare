package main

import (
	"strings"
	"testing"
)

func TestServerDoesNotActivateGeminiFromEnvironment(t *testing.T) {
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
