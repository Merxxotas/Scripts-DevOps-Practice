package main

import (
	"net"
	"net/http"
	"net/http/httptest"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

func TestMetricsBindFailureKeepsDaemonRunning(t *testing.T) {
	if os.Getenv("EVENTOPS_TEST_CHILD") == "1" {
		runStartCommand(os.Args[len(os.Args)-6:])
		return
	}
	listener, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	defer listener.Close()
	dir := t.TempDir()
	config := filepath.Join(dir, "rules.json")
	logPath := filepath.Join(dir, "eventops.log")
	if err := os.WriteFile(config, []byte(`{"rules":[{"name":"test","type":"webhook","endpoint":"/test","action":"echo test"}]}`), 0600); err != nil {
		t.Fatal(err)
	}
	cmd := exec.Command(os.Args[0], "-test.run=^TestMetricsBindFailureKeepsDaemonRunning$", "--",
		"--config", config, "--port", "0", "--metrics-address", listener.Addr().String())
	cmd.Env = append(os.Environ(), "EVENTOPS_TEST_CHILD=1", "EVENTOPS_WEBHOOK_SECRET=test")
	// The child must keep its log inside the test's temporary directory.
	cmd.Dir = dir
	if err := cmd.Start(); err != nil {
		t.Fatal(err)
	}
	done := make(chan error, 1)
	go func() { done <- cmd.Wait() }()
	defer func() { _ = cmd.Process.Kill(); <-done }()
	deadline := time.After(5 * time.Second)
	for {
		data, _ := os.ReadFile(logPath)
		log := string(data)
		if strings.Contains(log, "Failed to bind metrics listener:") &&
			strings.Contains(log, "EventOps Daemon is now active") {
			return
		}
		select {
		case err := <-done:
			done <- err
			data, _ := os.ReadFile(logPath)
			t.Fatalf("daemon exited after metrics bind failure: %v; log: %s", err, data)
		case <-deadline:
			t.Fatalf("daemon did not remain active after metrics bind failure; log: %s", log)
		case <-time.After(10 * time.Millisecond):
		}
	}
}

func TestMetricsServerDefaults(t *testing.T) {
	server := newMetricsServer("127.0.0.1:9090")
	if server.Addr != "127.0.0.1:9090" || server.ReadHeaderTimeout == 0 {
		t.Fatalf("unsafe metrics server: %+v", server)
	}
	for _, tc := range []struct {
		path string
		code int
	}{
		{"/metrics", http.StatusOK},
		{"/deploy", http.StatusNotFound},
	} {
		response := httptest.NewRecorder()
		server.Handler.ServeHTTP(response, httptest.NewRequest(http.MethodGet, tc.path, nil))
		if response.Code != tc.code {
			t.Errorf("%s status=%d, want %d", tc.path, response.Code, tc.code)
		}
	}
	if newMetricsServer("0.0.0.0:9090").Addr != "0.0.0.0:9090" {
		t.Fatal("explicit metrics bind ignored")
	}
}
