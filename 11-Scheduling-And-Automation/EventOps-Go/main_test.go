package main

import (
	"net/http"
	"net/http/httptest"
	"testing"
)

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
