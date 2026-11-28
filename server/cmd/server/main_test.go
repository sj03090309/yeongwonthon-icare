package main

import "testing"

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
