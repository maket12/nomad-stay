package httpapi

import (
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
)

func TestBookingRequiresBearerToken(t *testing.T) {
	t.Setenv("NOMADSTAY_DEMO_TOKEN_1", "test-token")
	t.Setenv("NOMADSTAY_DEMO_TOKEN_2", "")
	handler := testRouter(nil)

	tests := []struct {
		method string
		path   string
		auth   string
	}{
		{http.MethodPost, "/api/v1/bookings", ""},
		{http.MethodGet, "/api/v1/bookings/10000000-0000-4000-8000-000000000001", "Bearer wrong-token"},
	}
	for _, tt := range tests {
		request := httptest.NewRequest(tt.method, tt.path, nil)
		request.Header.Set("Authorization", tt.auth)
		response := httptest.NewRecorder()
		handler.ServeHTTP(response, request)
		if response.Code != http.StatusUnauthorized {
			t.Errorf("%s %s: got status %d, want 401", tt.method, tt.path, response.Code)
		}
	}
}

func TestBookingRequiresValidIdempotencyKey(t *testing.T) {
	t.Setenv("NOMADSTAY_DEMO_TOKEN_1", "test-token")
	request := httptest.NewRequest(http.MethodPost, "/api/v1/bookings", strings.NewReader(`{
		"room_id":"20000000-0000-4000-8000-000000000001","check_in":"2027-01-15","check_out":"2027-01-25","guests":2
	}`))
	request.Header.Set("Authorization", "Bearer test-token")
	request.Header.Set("Idempotency-Key", "not-a-uuid")
	response := httptest.NewRecorder()

	testRouter(nil).ServeHTTP(response, request)

	if response.Code != http.StatusBadRequest || !strings.Contains(response.Body.String(), "Idempotency-Key") {
		t.Errorf("want an invalid key error, got %d: %s", response.Code, response.Body)
	}
}
