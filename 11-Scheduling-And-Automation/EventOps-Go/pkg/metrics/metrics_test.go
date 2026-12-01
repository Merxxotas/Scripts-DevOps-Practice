package metrics_test

import (
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/Merxxotas/Scripts-DevOps-Practice/11-Scheduling-And-Automation/EventOps-Go/pkg/executor"
	"github.com/Merxxotas/Scripts-DevOps-Practice/11-Scheduling-And-Automation/EventOps-Go/pkg/metrics"
)

func TestWebhookMetricsPreserveResponse(t *testing.T) {
	h := metrics.Webhook(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.WriteHeader(http.StatusUnauthorized)
		_, _ = w.Write([]byte("rejected"))
	}))
	response := httptest.NewRecorder()
	h.ServeHTTP(response, httptest.NewRequest(http.MethodPost, "/private-rule", nil))
	if response.Code != 401 || response.Body.String() != "rejected" {
		t.Fatalf("response changed: %d %q", response.Code, response.Body.String())
	}
	scrape := httptest.NewRecorder()
	metrics.Handler().ServeHTTP(scrape, httptest.NewRequest(http.MethodGet, "/metrics", nil))
	if scrape.Code != 200 {
		t.Fatalf("scrape status: %d", scrape.Code)
	}
	for _, line := range []string{
		`eventops_webhook_requests_total{code="401",method="post"} 1`,
		`eventops_webhook_duration_seconds_count{code="401",method="post"} 1`,
	} {
		if !strings.Contains(scrape.Body.String(), line) {
			t.Errorf("missing metric %s", line)
		}
	}
	if strings.Contains(scrape.Body.String(), "private-rule") {
		t.Fatal("request path leaked into metrics")
	}
}

func TestExecutorMetricsRecordOutcomes(t *testing.T) {
	for _, tc := range []struct {
		action string
		result string
		code   int
	}{
		{"echo metric-ok", "success", 0},
		{"exit 7", "failure", 7},
	} {
		t.Run(tc.result, func(t *testing.T) {
			result := executor.ExecuteSync(tc.action, "private-rule")
			if result.ExitCode != tc.code {
				t.Fatalf("exit = %d, want %d", result.ExitCode, tc.code)
			}
			if tc.code == 0 && (result.Err != nil || result.Stdout != "metric-ok\n" || result.Stderr != "") {
				t.Fatalf("success output changed: %+v", result)
			}
			if tc.code != 0 && (result.Err == nil || result.Stdout != "" || result.Stderr != "") {
				t.Fatalf("failure output changed: %+v", result)
			}
		})
	}
	result := executor.ExecuteSyncTimeout("echo too-late", "private-rule", -time.Second)
	if result.Err == nil || result.ExitCode != -1 {
		t.Fatalf("expired execution changed: %+v", result)
	}
	scrape := httptest.NewRecorder()
	metrics.Handler().ServeHTTP(scrape, httptest.NewRequest(http.MethodGet, "/metrics", nil))
	for _, outcome := range []string{"success", "failure", "timeout"} {
		for _, name := range []string{"eventops_executor_actions_total", "eventops_executor_duration_seconds_count"} {
			line := name + `{outcome="` + outcome + `"} 1`
			if !strings.Contains(scrape.Body.String(), line) {
				t.Errorf("missing metric %s", line)
			}
		}
	}
	if strings.Contains(scrape.Body.String(), "private-rule") {
		t.Fatal("rule leaked into metrics")
	}
}
