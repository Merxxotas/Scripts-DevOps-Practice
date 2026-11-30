// Package executor safely executes shell commands asynchronously or synchronously.
package executor

import (
	"bufio"
	"context"
	"fmt"
	"io"
	"os/exec"
	"runtime"
	"strings"
	"sync"
	"time"

	"github.com/Merxxotas/Scripts-DevOps-Practice/11-Scheduling-And-Automation/EventOps-Go/pkg/logger"
	"github.com/Merxxotas/Scripts-DevOps-Practice/11-Scheduling-And-Automation/EventOps-Go/pkg/metrics"
)

// DefaultActionTimeout bounds how long an action may run before it is killed.
const DefaultActionTimeout = 300 * time.Second

// Result holds the execution outcome of a shell command.
type Result struct {
	ExitCode int
	Stdout   string
	Stderr   string
	Err      error
}

// ExecuteSync runs a shell command synchronously with DefaultActionTimeout.
func ExecuteSync(action string, ruleName string) Result {
	return ExecuteSyncTimeout(action, ruleName, DefaultActionTimeout)
}

// ExecuteSyncTimeout runs a shell command synchronously, killing it after timeout.
func ExecuteSyncTimeout(action string, ruleName string, timeout time.Duration) Result {
	started := time.Now()
	ctx, cancel := context.WithTimeout(context.Background(), timeout)
	defer cancel()
	result := executeSyncContext(ctx, action, ruleName)
	metrics.ObserveAction(result.Err == nil, ctx.Err() == context.DeadlineExceeded, time.Since(started))
	return result
}

func executeSyncContext(ctx context.Context, action string, ruleName string) Result {
	tag := ""
	if ruleName != "" {
		tag = fmt.Sprintf("[%s]", ruleName)
	}

	logger.Info("Executor", "Executing action %s: %s", tag, action)

	var cmd *exec.Cmd
	if runtime.GOOS == "windows" {
		cmd = exec.CommandContext(ctx, "cmd.exe", "/C", action)
	} else {
		cmd = exec.CommandContext(ctx, "sh", "-c", action)
	}
	configureKill(cmd)

	stdoutPipe, err := cmd.StdoutPipe()
	if err != nil {
		logger.Error("Executor", "Failed to create stdout pipe %s: %v", tag, err)
		return Result{ExitCode: -1, Err: err}
	}

	stderrPipe, err := cmd.StderrPipe()
	if err != nil {
		logger.Error("Executor", "Failed to create stderr pipe %s: %v", tag, err)
		return Result{ExitCode: -1, Err: err}
	}

	var stdoutBuf, stderrBuf strings.Builder
	var wg sync.WaitGroup
	wg.Add(2)

	// Stream stdout
	go func() {
		defer wg.Done()
		scanAndLog(stdoutPipe, &stdoutBuf, func(line string) {
			logger.Info("Executor", "[stdout %s] %s", tag, line)
		})
	}()

	// Stream stderr
	go func() {
		defer wg.Done()
		scanAndLog(stderrPipe, &stderrBuf, func(line string) {
			logger.Warn("Executor", "[stderr %s] %s", tag, line)
		})
	}()

	if err := cmd.Start(); err != nil {
		logger.Error("Executor", "Failed to start command %s: %v", tag, err)
		return Result{ExitCode: -1, Err: err}
	}

	// IMPORTANT: Wait for stdout/stderr scanners to finish reading EOF BEFORE calling cmd.Wait().
	// Standard Go exec.Cmd closes pipes inside cmd.Wait(), which causes race conditions if called first.
	wg.Wait()
	err = cmd.Wait()

	if ctx.Err() == context.DeadlineExceeded {
		logger.Error("Executor", "Action %s timed out and was killed: %s", tag, action)
		return Result{
			ExitCode: -1,
			Stdout:   stdoutBuf.String(),
			Stderr:   stderrBuf.String(),
			Err:      fmt.Errorf("action timed out: %w", ctx.Err()),
		}
	}

	exitCode := 0
	if err != nil {
		if exitErr, ok := err.(*exec.ExitError); ok {
			exitCode = exitErr.ExitCode()
		} else {
			exitCode = -1
		}
		logger.Error("Executor", "Action %s failed with exit code %d: %s", tag, exitCode, action)
	} else {
		logger.Info("Executor", "Action %s completed successfully.", tag)
	}

	return Result{
		ExitCode: exitCode,
		Stdout:   stdoutBuf.String(),
		Stderr:   stderrBuf.String(),
		Err:      err,
	}
}

// ExecuteAsync spawns a goroutine to execute a shell command asynchronously.
func ExecuteAsync(action string, ruleName string) {
	go func() {
		_ = ExecuteSync(action, ruleName)
	}()
}

func scanAndLog(r io.Reader, buf *strings.Builder, logFn func(string)) {
	scanner := bufio.NewScanner(r)
	for scanner.Scan() {
		line := scanner.Text()
		buf.WriteString(line + "\n")
		logFn(line)
	}
}
