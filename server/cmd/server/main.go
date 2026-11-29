package main

import (
	"context"
	"errors"
	"fmt"
	"log"
	"net"
	"net/http"
	"os"
	"os/signal"
	"syscall"
	"time"

	"github.com/sj03090309/yeongwonthon-icare/server/internal/api"
)

func main() {
	if err := run(); err != nil {
		log.Print(err)
		os.Exit(1)
	}
}

func listenAddress() string {
	if addr := os.Getenv("ICARE_LISTEN_ADDR"); addr != "" {
		return addr
	}
	return "127.0.0.1:8000"
}

func configureAnalyzer(addr string, config *api.Config) error {
	switch os.Getenv("ICARE_AI_PROVIDER") {
	case "", "rule_based":
		return nil
	case "codex":
		host, _, err := net.SplitHostPort(addr)
		if err != nil || !net.ParseIP(host).IsLoopback() {
			return errors.New("ICARE_AI_PROVIDER=codex requires a loopback listen address such as 127.0.0.1:8000")
		}
		analyzer, err := api.NewCodexAnalyzer(os.Getenv("ICARE_CODEX_BIN"), os.Getenv("ICARE_CODEX_MODEL"))
		if err != nil {
			return err
		}
		config.Analyzer = analyzer
		config.ModelName = "codex-questions-v2/" + analyzer.Model()
		return nil
	default:
		return errors.New("ICARE_AI_PROVIDER must be rule_based or codex")
	}
}

func run() error {
	path := os.Getenv("ICARE_DB_PATH")
	if path == "" {
		path = "icare.sqlite3"
	}
	var demoCode string
	if os.Getenv("ICARE_DEMO_ENABLED") == "true" {
		demoCode = os.Getenv("ICARE_DEMO_ACCESS_CODE")
		if demoCode == "" {
			return fmt.Errorf("ICARE_DEMO_ACCESS_CODE is required when demo mode is enabled")
		}
	}
	addr := listenAddress()
	config := api.Config{
		DatabasePath:           path,
		DemoCode:               demoCode,
		SimulatedBilling:       os.Getenv("ICARE_SIMULATED_BILLING") == "true",
		AllowedWebOrigin:       os.Getenv("ICARE_WEB_ORIGIN"),
		SupabaseURL:            os.Getenv("ICARE_SUPABASE_URL"),
		SupabasePublishableKey: os.Getenv("ICARE_SUPABASE_PUBLISHABLE_KEY"),
	}
	if err := configureAnalyzer(addr, &config); err != nil {
		return err
	}
	app, err := api.New(config)
	if err != nil {
		return err
	}
	defer app.Close()
	server := &http.Server{Addr: addr, Handler: app, ReadHeaderTimeout: 5 * time.Second}
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()
	errs := make(chan error, 1)
	go func() { errs <- server.ListenAndServe() }()
	select {
	case err := <-errs:
		if !errors.Is(err, http.ErrServerClosed) {
			return err
		}
	case <-ctx.Done():
		shutdownCtx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
		defer cancel()
		if err := server.Shutdown(shutdownCtx); err != nil {
			return err
		}
	}
	return nil
}
