// Package metrics exposes bounded Prometheus metrics for EventOps activity.
package metrics

import (
	"net/http"
	"time"

	"github.com/prometheus/client_golang/prometheus"
	"github.com/prometheus/client_golang/prometheus/promhttp"
)

var registry = prometheus.NewRegistry()
var webhookRequests = prometheus.NewCounterVec(prometheus.CounterOpts{
	Name: "eventops_webhook_requests_total",
	Help: "Webhook requests by HTTP status and method.",
}, []string{"code", "method"})
var webhookDuration = prometheus.NewHistogramVec(prometheus.HistogramOpts{
	Name: "eventops_webhook_duration_seconds",
	Help: "Webhook handling duration in seconds.",
}, []string{"code", "method"})
var executorActions = prometheus.NewCounterVec(prometheus.CounterOpts{
	Name: "eventops_executor_actions_total",
	Help: "Completed action attempts by outcome.",
}, []string{"outcome"})
var executorDuration = prometheus.NewHistogramVec(prometheus.HistogramOpts{
	Name: "eventops_executor_duration_seconds",
	Help: "Action execution duration in seconds.",
}, []string{"outcome"})

func init() {
	registry.MustRegister(webhookRequests, webhookDuration, executorActions, executorDuration)
}

// Handler returns the scrape handler for the dedicated metrics listener.
func Handler() http.Handler {
	return promhttp.HandlerFor(registry, promhttp.HandlerOpts{})
}

// Webhook instruments a handler without recording paths, bodies, or rule names.
func Webhook(next http.Handler) http.Handler {
	return promhttp.InstrumentHandlerCounter(webhookRequests,
		promhttp.InstrumentHandlerDuration(webhookDuration, next))
}

// ObserveAction records an attempt using only a fixed outcome label.
func ObserveAction(success, timedOut bool, duration time.Duration) {
	outcome := "failure"
	if timedOut {
		outcome = "timeout"
	} else if success {
		outcome = "success"
	}
	executorActions.WithLabelValues(outcome).Inc()
	executorDuration.WithLabelValues(outcome).Observe(duration.Seconds())
}
