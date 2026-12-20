package httpapi

import (
	"net/http"
	"time"

	"github.com/maket12/nomad-stay/backend/internal/domain"
	"github.com/maket12/nomad-stay/backend/internal/service"
)

type bookingHandler struct {
	bookings *service.Bookings
}

type bookingRequest struct {
	RoomID   string `json:"room_id"`
	CheckIn  string `json:"check_in"`
	CheckOut string `json:"check_out"`
	Guests   int    `json:"guests"`
}

type bookingResponse struct {
	BookingID     string               `json:"booking_id"`
	RoomID        string               `json:"room_id"`
	CheckIn       string               `json:"check_in"`
	CheckOut      string               `json:"check_out"`
	Guests        int                  `json:"guests"`
	Status        domain.BookingStatus `json:"status"`
	HoldExpiresAt time.Time            `json:"hold_expires_at"`
	Currency      string               `json:"currency"`
	Pricing       pricingResponse      `json:"pricing"`
}

type bookingListResponse struct {
	Items []bookingResponse `json:"items"`
}

func (h bookingHandler) create(w http.ResponseWriter, r *http.Request, userID string) {
	key := r.Header.Get("Idempotency-Key")
	if !uuidPattern.MatchString(key) {
		writeError(w, http.StatusBadRequest, "Idempotency-Key must be a UUID")
		return
	}
	var input bookingRequest
	if !readJSON(w, r, &input) {
		writeError(w, http.StatusBadRequest, "invalid booking request")
		return
	}
	if !uuidPattern.MatchString(input.RoomID) {
		writeError(w, http.StatusBadRequest, "room_id must be a UUID")
		return
	}

	result, created, err := h.bookings.Reserve(r.Context(), userID, key, input.RoomID, service.StayRequest{
		CheckIn: input.CheckIn, CheckOut: input.CheckOut, Guests: input.Guests,
	})
	if err != nil {
		writeServiceError(w, err, "could not process booking")
		return
	}
	status := http.StatusOK
	if created {
		status = http.StatusCreated
	}
	writeJSON(w, status, bookingJSON(result))
}

func (h bookingHandler) get(w http.ResponseWriter, r *http.Request, userID string) {
	id := r.PathValue("booking_id")
	if !uuidPattern.MatchString(id) {
		writeError(w, http.StatusNotFound, "booking not found")
		return
	}
	result, err := h.bookings.Get(r.Context(), userID, id)
	if err != nil {
		writeServiceError(w, err, "could not process booking")
		return
	}
	writeJSON(w, http.StatusOK, bookingJSON(result))
}

func (h bookingHandler) list(w http.ResponseWriter, r *http.Request, userID string) {
	bookings, err := h.bookings.List(r.Context(), userID)
	if err != nil {
		writeServiceError(w, err, "could not load bookings")
		return
	}
	items := make([]bookingResponse, len(bookings))
	for i, booking := range bookings {
		items[i] = bookingJSON(booking)
	}
	w.Header().Set("Cache-Control", "no-store")
	writeJSON(w, http.StatusOK, bookingListResponse{Items: items})
}

func (h bookingHandler) demoPayment(w http.ResponseWriter, r *http.Request, userID string) {
	id := r.PathValue("booking_id")
	if !uuidPattern.MatchString(id) {
		writeError(w, http.StatusNotFound, "booking not found")
		return
	}
	var input struct {
		Outcome string `json:"outcome"`
	}
	if !readJSON(w, r, &input) {
		writeError(w, http.StatusBadRequest, "invalid payment request")
		return
	}

	result, err := h.bookings.DemoPayment(r.Context(), userID, id, input.Outcome)
	if err != nil {
		writeServiceError(w, err, "could not process booking")
		return
	}
	writeJSON(w, http.StatusOK, bookingJSON(result))
}

func bookingJSON(result domain.Booking) bookingResponse {
	return bookingResponse{
		BookingID:     result.BookingID,
		RoomID:        result.RoomID,
		CheckIn:       result.Stay.CheckIn.Format(domain.DateLayout),
		CheckOut:      result.Stay.CheckOut.Format(domain.DateLayout),
		Guests:        result.Stay.Guests,
		Status:        result.Status,
		HoldExpiresAt: result.HoldExpiresAt.UTC(),
		Currency:      domain.CurrencyUSD,
		Pricing:       priceJSON(result.Rate, result.Stay.Nights()),
	}
}
