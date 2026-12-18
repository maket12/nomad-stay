package httpapi

import (
	"database/sql"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"testing"

	"github.com/maket12/nomad-stay/backend/internal/domain"
	"github.com/maket12/nomad-stay/backend/internal/postgres"
	"github.com/maket12/nomad-stay/backend/internal/service"
)

func testRouter(db *sql.DB) http.Handler {
	store := postgres.NewStore(db)
	return NewRouter(service.NewCatalog(store), service.NewBookings(store),
		os.Getenv("NOMADSTAY_DEMO_TOKEN_1"), os.Getenv("NOMADSTAY_DEMO_TOKEN_2"), nil)
}

func TestSearchRejectsInvalidRequest(t *testing.T) {
	tests := []struct {
		name string
		body string
	}{
		{"missing city", `{"check_in":"2027-01-15","check_out":"2027-01-25","guests":2}`},
		{"same dates", `{"city":"Ho Chi Minh City","check_in":"2027-01-15","check_out":"2027-01-15","guests":2}`},
		{"negative budget", `{"city":"Ho Chi Minh City","check_in":"2027-01-15","check_out":"2027-01-25","guests":2,"filters":{"max_total_price":-1}}`},
		{"other currency", `{"city":"Ho Chi Minh City","check_in":"2027-01-15","check_out":"2027-01-25","guests":2,"currency":"EUR"}`},
		{"extra JSON", `{"city":"Ho Chi Minh City","check_in":"2027-01-15","check_out":"2027-01-25","guests":2}{}`},
	}

	handler := testRouter(nil)
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			request := httptest.NewRequest(http.MethodPost, "/api/v1/properties/search", strings.NewReader(tt.body))
			response := httptest.NewRecorder()
			handler.ServeHTTP(response, request)
			if response.Code != http.StatusBadRequest {
				t.Errorf("status = %d, want 400; response: %s", response.Code, response.Body)
			}
		})
	}
}

func TestDetailsRejectsInvalidGuestCount(t *testing.T) {
	request := httptest.NewRequest(http.MethodGet, "/api/v1/properties/10000000-0000-4000-8000-000000000001?check_in=2027-01-15&check_out=2027-01-25&guests=two", nil)
	response := httptest.NewRecorder()

	testRouter(nil).ServeHTTP(response, request)

	if response.Code != http.StatusBadRequest {
		t.Errorf("status = %d, want 400; response: %s", response.Code, response.Body)
	}
}

func TestPricingShowsFeesAndDepositSeparately(t *testing.T) {
	got := priceJSON(domain.Rate{
		NightlyCents: 5800, FeesCents: 4500, PayAtPropertyCents: 1000, RefundableDepositCents: 5000,
	}, 10)
	want := pricingResponse{
		PricePerNight:     58,
		TaxesAndFeesTotal: 45,
		FinalTotalPrice:   625,
		PayableNow:        615,
		PayableAtProperty: 10,
		RefundableDeposit: 50,
	}
	if got != want {
		t.Errorf("pricing = %+v, want %+v", got, want)
	}
}
