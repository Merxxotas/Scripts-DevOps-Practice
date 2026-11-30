// EventOps-Go is a cross-platform, event-driven automation daemon written in Go.
package main

import (
	"context"
	"errors"
	"flag"
	"fmt"
	"net"
	"net/http"
	"os"
	"os/signal"
	"syscall"
	"time"

	"github.com/Merxxotas/Scripts-DevOps-Practice/11-Scheduling-And-Automation/EventOps-Go/pkg/logger"
	"github.com/Merxxotas/Scripts-DevOps-Practice/11-Scheduling-And-Automation/EventOps-Go/pkg/metrics"
	"github.com/Merxxotas/Scripts-DevOps-Practice/11-Scheduling-And-Automation/EventOps-Go/pkg/ruleengine"
	"github.com/Merxxotas/Scripts-DevOps-Practice/11-Scheduling-And-Automation/EventOps-Go/pkg/triggers"
)

func main() {
	if len(os.Args) < 2 {
		printUsage()
		os.Exit(1)
	}

	command := os.Args[1]
	switch command {
	case "start":
		runStartCommand(os.Args[2:])
	case "-h", "--help", "help":
		printUsage()
	default:
		fmt.Printf("Unknown command: %s\n", command)
		printUsage()
		os.Exit(1)
	}
}

func printUsage() {
	fmt.Println("EventOps-Go - Cross-platform Event-Driven Automation Daemon")
	fmt.Println("\nUsage:")
	fmt.Println("  eventops start [options]")
	fmt.Println("\nOptions for start:")
	fmt.Println("  --config, -c    Path to rules.json configuration file (default: rules.json)")
	fmt.Println("  --host          Host interface for Webhook server (default: 127.0.0.1)")
	fmt.Println("                  pass 0.0.0.0 only behind a firewall or reverse proxy")
	fmt.Println("  --port, -p      Port for Webhook server (default: 8080)")
	fmt.Println("  --metrics-address  Metrics bind address (default: 127.0.0.1:9090)")
	fmt.Println("  --log-file      Path to log file (default: eventops.log)")
	fmt.Println("  --log-level     Logging level: DEBUG, INFO, WARN, ERROR (default: INFO)")
	fmt.Println("\nEnvironment:")
	fmt.Println("  EVENTOPS_WEBHOOK_SECRET   Required. Shared HMAC secret used to verify")
	fmt.Println("                            X-Hub-Signature-256 on incoming webhooks.")
	fmt.Println("                            The daemon refuses to start the webhook listener")
	fmt.Println("                            without it. Generate with: openssl rand -hex 32")
}

func runStartCommand(args []string) {
	fs := flag.NewFlagSet("start", flag.ExitOnError)
	configPath := fs.String("config", "rules.json", "Path to rules.json configuration file")
	fs.StringVar(configPath, "c", "rules.json", "Path to rules.json configuration file (shorthand)")
	host := fs.String("host", "127.0.0.1", "Host interface for Webhook server (pass 0.0.0.0 only behind a firewall or reverse proxy)")
	port := fs.Int("port", 8080, "Port for Webhook server")
	fs.IntVar(port, "p", 8080, "Port for Webhook server (shorthand)")
	metricsAddress := fs.String("metrics-address", "127.0.0.1:9090", "Metrics bind address")
	logFile := fs.String("log-file", "eventops.log", "Path to log file")
	logLevelStr := fs.String("log-level", "INFO", "Logging level")

	_ = fs.Parse(args)

	logLevel := logger.ParseLogLevel(*logLevelStr)
	l, err := logger.InitLogger(*logFile, logLevel)
	if err != nil {
		fmt.Printf("Error initializing logger: %v\n", err)
		os.Exit(1)
	}
	defer l.Close()

	logger.Info("Main", "Starting EventOps Daemon (Go Edition)...")
	logger.Info("Main", "Loading configuration from: %s", *configPath)

	re := ruleengine.NewRuleEngine()
	if _, err := re.LoadFromFile(*configPath); err != nil {
		logger.Error("Main", "Configuration error: %v", err)
		os.Exit(1)
	}

	// Secret resolution happens inside NewWebhookServer (argument wins, then
	// EVENTOPS_WEBHOOK_SECRET). Start fails closed when no secret is set.
	webhookServer := triggers.NewWebhookServer(re, *host, *port, "")
	if err := webhookServer.Start(); err != nil {
		logger.Error("Main", "Failed to start Webhook Server: %v", err)
		os.Exit(1)
	}

	fileWatcher := triggers.NewFileWatcherManager(re, 2.0)
	if err := fileWatcher.Start(); err != nil {
		logger.Error("Main", "Failed to start File Watcher: %v", err)
		_ = webhookServer.Stop()
		os.Exit(1)
	}

	metricsServer := newMetricsServer(*metricsAddress)
	metricsListener, err := net.Listen("tcp", metricsServer.Addr)
	if err != nil {
		logger.Error("Main", "Failed to bind metrics listener: %v", err)
		fileWatcher.Stop()
		_ = webhookServer.Stop()
		os.Exit(1)
	}
	defer metricsListener.Close()
	go func() {
		if err := metricsServer.Serve(metricsListener); err != nil && !errors.Is(err, http.ErrServerClosed) {
			logger.Error("Main", "Metrics server failed: %v", err)
		}
	}()
	logger.Info("Main", "Metrics listening on http://%s/metrics", metricsListener.Addr())
	logger.Info("Main", "EventOps Daemon is now active and monitoring events.")

	// Handle OS shutdown signals cleanly
	stopChan := make(chan os.Signal, 1)
	signal.Notify(stopChan, os.Interrupt, syscall.SIGTERM)

	sig := <-stopChan
	logger.Info("Main", "Received OS signal %v. Initiating graceful shutdown...", sig)

	fileWatcher.Stop()
	_ = webhookServer.Stop()
	ctx, cancel := context.WithTimeout(context.Background(), 2*time.Second)
	defer cancel()
	if err := metricsServer.Shutdown(ctx); err != nil {
		logger.Error("Main", "Metrics shutdown failed: %v", err)
	}

	// Brief pause to allow pending goroutine logs to flush
	time.Sleep(200 * time.Millisecond)
	logger.Info("Main", "EventOps Daemon shutdown complete.")
}

func newMetricsServer(address string) *http.Server {
	mux := http.NewServeMux()
	mux.Handle("/metrics", metrics.Handler())
	return &http.Server{
		Addr:              address,
		Handler:           mux,
		ReadHeaderTimeout: 10 * time.Second,
		ReadTimeout:       30 * time.Second,
		WriteTimeout:      30 * time.Second,
		IdleTimeout:       60 * time.Second,
	}
}
