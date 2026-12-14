package httpapi

import (
	"net/http"
	"strconv"
	"time"

	"github.com/maket12/nomad-stay/backend/internal/domain"
	"github.com/maket12/nomad-stay/backend/internal/service"
)

type catalogHandler struct {
	catalog *service.Catalog
}

type searchRequest struct {
	City     string `json:"city"`
	CheckIn  string `json:"check_in"`
	CheckOut string `json:"check_out"`
	Guests   int    `json:"guests"`
	Currency string `json:"currency"`
	Filters  struct {
		MaxTotalPrice        *float64 `json:"max_total_price"`
		MinWiFiMbps          *int     `json:"min_wifi_mbps"`
		HasVerifiedWorkspace bool     `json:"has_verified_workspace"`
	} `json:"filters"`
}

type searchMeta struct {
	TotalFound int    `json:"total_found"`
	Nights     int    `json:"nights"`
	Currency   string `json:"currency"`
}

type searchResponse struct {
	Meta  searchMeta           `json:"meta"`
	Items []searchItemResponse `json:"items"`
}

type searchItemResponse struct {
	propertySummaryResponse
	RoomID  string          `json:"room_id"`
	Pricing pricingResponse `json:"pricing"`
}

type propertySummaryResponse struct {
	PropertyID   string               `json:"property_id"`
	Title        string               `json:"title"`
	City         string               `json:"city"`
	PropertyType string               `json:"property_type"`
	IsDemo       bool                 `json:"is_demo"`
	NomadMetrics nomadMetricsResponse `json:"nomad_metrics"`
}

type propertyResponse struct {
	propertySummaryResponse
	Description string         `json:"description"`
	Rooms       []roomResponse `json:"rooms"`
}

type nomadMetricsResponse struct {
	WiFiDownloadMbps     *int       `json:"wifi_download_mbps"`
	LastVerifiedAt       *time.Time `json:"last_verified_at"`
	WiFiSource           *string    `json:"wifi_source"`
	HasVerifiedWorkspace *bool      `json:"has_verified_workspace"`
}

type roomResponse struct {
	RoomID   string          `json:"room_id"`
	Name     string          `json:"name"`
	Capacity int             `json:"capacity"`
	Pricing  pricingResponse `json:"pricing"`
}

type pricingResponse struct {
	PricePerNight     float64 `json:"price_per_night"`
	TaxesAndFeesTotal float64 `json:"taxes_and_fees_total"`
	FinalTotalPrice   float64 `json:"final_total_price"`
	PayableNow        float64 `json:"payable_now"`
	PayableAtProperty float64 `json:"payable_at_property"`
	RefundableDeposit float64 `json:"refundable_deposit"`
}

func (h catalogHandler) search(w http.ResponseWriter, r *http.Request) {
	var input searchRequest
	if !readJSON(w, r, &input) {
		writeError(w, http.StatusBadRequest, "invalid search request")
		return
	}

	result, err := h.catalog.Search(r.Context(), service.SearchQuery{
		City:     input.City,
		Currency: input.Currency,
		Stay:     service.StayRequest{CheckIn: input.CheckIn, CheckOut: input.CheckOut, Guests: input.Guests},
		Filters: service.SearchFilters{
			MaxTotalPrice:        input.Filters.MaxTotalPrice,
			MinWiFiMbps:          input.Filters.MinWiFiMbps,
			HasVerifiedWorkspace: input.Filters.HasVerifiedWorkspace,
		},
	})
	if err != nil {
		writeServiceError(w, err, "could not load catalog")
		return
	}

	items := make([]searchItemResponse, 0, len(result.Items))
	for _, item := range result.Items {
		items = append(items, searchItemResponse{
			propertySummaryResponse: propertySummaryJSON(item.PropertySummary),
			RoomID:                  item.Room.RoomID,
			Pricing:                 priceJSON(item.Room.Rate, result.Nights),
		})
	}
	writeJSON(w, http.StatusOK, searchResponse{
		Meta:  searchMeta{TotalFound: len(items), Nights: result.Nights, Currency: domain.CurrencyUSD},
		Items: items,
	})
}

func (h catalogHandler) details(w http.ResponseWriter, r *http.Request) {
	id := r.PathValue("property_id")
	if !uuidPattern.MatchString(id) {
		writeError(w, http.StatusNotFound, "property not found")
		return
	}

	query := r.URL.Query()
	guests := 1
	if query.Has("guests") {
		value, err := strconv.Atoi(query.Get("guests"))
		if err != nil {
			writeError(w, http.StatusBadRequest, "guests must be a positive integer")
			return
		}
		guests = value
	}
	result, err := h.catalog.Details(r.Context(), id, service.StayRequest{
		CheckIn: query.Get("check_in"), CheckOut: query.Get("check_out"), Guests: guests,
	})
	if err != nil {
		writeServiceError(w, err, "could not load property")
		return
	}

	property := result.Property
	rooms := make([]roomResponse, 0, len(property.Rooms))
	for _, offer := range property.Rooms {
		rooms = append(rooms, roomResponse{
			RoomID: offer.RoomID, Name: offer.Name, Capacity: offer.Capacity,
			Pricing: priceJSON(offer.Rate, result.Nights),
		})
	}
	writeJSON(w, http.StatusOK, propertyResponse{
		propertySummaryResponse: propertySummaryJSON(property.PropertySummary),
		Description:             property.Description,
		Rooms:                   rooms,
	})
}

func propertySummaryJSON(entry domain.PropertySummary) propertySummaryResponse {
	return propertySummaryResponse{
		PropertyID:   entry.PropertyID,
		Title:        entry.Title,
		City:         entry.City,
		PropertyType: entry.PropertyType,
		IsDemo:       entry.IsDemo,
		NomadMetrics: nomadMetricsResponse(entry.NomadMetrics),
	}
}

func priceJSON(rate domain.Rate, nights int) pricingResponse {
	return pricingResponse{
		PricePerNight:     float64(rate.NightlyCents) / 100,
		TaxesAndFeesTotal: float64(rate.FeesCents) / 100,
		FinalTotalPrice:   float64(rate.TotalCents(nights)) / 100,
		PayableNow:        float64(rate.PayableNowCents(nights)) / 100,
		PayableAtProperty: float64(rate.PayAtPropertyCents) / 100,
		RefundableDeposit: float64(rate.RefundableDepositCents) / 100,
	}
}
