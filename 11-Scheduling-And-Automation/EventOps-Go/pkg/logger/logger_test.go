package logger_test

import (
	"os"
	"path/filepath"
	"strings"
	"testing"

	"github.com/Merxxotas/Scripts-DevOps-Practice/11-Scheduling-And-Automation/EventOps-Go/pkg/logger"
)

func TestLogLevels(t *testing.T) {
	for _, tc := range []struct {
		input string
		level logger.LogLevel
		label string
	}{
		{"debug", logger.DEBUG, "DEBUG"},
		{" INFO ", logger.INFO, "INFO"},
		{"warn", logger.WARN, "WARNING"},
		{"warning", logger.WARN, "WARNING"},
		{"error", logger.ERROR, "ERROR"},
		{"unknown", logger.INFO, "INFO"},
	} {
		t.Run(tc.input, func(t *testing.T) {
			level := logger.ParseLogLevel(tc.input)
			if level != tc.level || level.String() != tc.label {
				t.Fatalf("level = %v (%s), want %v (%s)", level, level, tc.level, tc.label)
			}
		})
	}
}

func TestFileLoggingAndLevelFilter(t *testing.T) {
	path := filepath.Join(t.TempDir(), "logs", "eventops.log")
	l, err := logger.InitLogger(path, logger.INFO)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(l.Close)
	if logger.Get() != l {
		t.Fatal("Get must return the initialized logger")
	}
	logger.Debug("Test", "hidden message")
	logger.Info("Test", "info %d", 42)
	logger.Warn("Test", "warning message")
	logger.Error("Test", "error message")
	l.SetLevel(logger.DEBUG)
	logger.Debug("Test", "visible message")
	l.Close()

	data, err := os.ReadFile(path)
	if err != nil {
		t.Fatal(err)
	}
	lines := strings.Split(strings.TrimSpace(string(data)), "\n")
	want := []string{
		"[INFO] [Test] info 42",
		"[WARNING] [Test] warning message",
		"[ERROR] [Test] error message",
		"[DEBUG] [Test] visible message",
	}
	if len(lines) != len(want) {
		t.Fatalf("got %d log lines, want %d: %s", len(lines), len(want), data)
	}
	for i, suffix := range want {
		if !strings.HasSuffix(lines[i], suffix) {
			t.Errorf("line %d = %q, want suffix %q", i, lines[i], suffix)
		}
	}
}
