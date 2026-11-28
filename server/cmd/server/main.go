package main

import (
	"context"
	"errors"
	"fmt"
	"log"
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
	var analyzer api.Analyzer
	model := os.Getenv("GEMINI_MODEL")
	key := os.Getenv("GEMINI_API_KEY")
	if key != "" && model != "" {
		gemini, err := api.NewGeminiAnalyzer(context.Background(), key, model)
		if err != nil {
			return err
		}
		analyzer = gemini
	} else if key != "" || model != "" {
		return fmt.Errorf("GEMINI_API_KEY and GEMINI_MODEL must both be set")
	}
	app, err := api.New(api.Config{DatabasePath: path, DemoCode: demoCode, Analyzer: analyzer, ModelName: model, AllowedWebOrigin: os.Getenv("ICARE_WEB_ORIGIN")})
	if err != nil {
		return err
	}
	defer app.Close()
	server := &http.Server{Addr: listenAddress(), Handler: app, ReadHeaderTimeout: 5 * time.Second}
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
