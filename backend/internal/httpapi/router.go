package httpapi

import (
	"encoding/json"
	"errors"
	"io"
	"log"
	"net/http"
	"regexp"

	"github.com/maket12/nomad-stay/backend/internal/domain"
	"github.com/maket12/nomad-stay/backend/internal/service"
)

var uuidPattern = regexp.MustCompile(`^[a-fA-F0-9]{8}-[a-fA-F0-9]{4}-[a-fA-F0-9]{4}-[a-fA-F0-9]{4}-[a-fA-F0-9]{12}$`)

func NewRouter(catalog *service.Catalog, bookings *service.Bookings, demoToken1, demoToken2 string, auth *service.Auth) http.Handler {
	catalogAPI := catalogHandler{catalog: catalog}
	bookingAPI := bookingHandler{bookings: bookings}
	bookingAccess := bearerAuth{auth: auth, demoToken1: demoToken1, demoToken2: demoToken2}
	accountAccess := bearerAuth{auth: auth}
	authAPI := authHandler{auth: auth}
	router := http.NewServeMux()
	router.HandleFunc("GET /health", func(w http.ResponseWriter, _ *http.Request) {
		writeJSON(w, http.StatusOK, map[string]string{"status": "ok"})
	})
	router.HandleFunc("POST /api/v1/properties/search", catalogAPI.search)
	router.HandleFunc("GET /api/v1/properties/{property_id}", catalogAPI.details)
	router.HandleFunc("POST /api/v1/bookings", bookingAccess.withUser(bookingAPI.create))
	router.HandleFunc("GET /api/v1/bookings/{booking_id}", bookingAccess.withUser(bookingAPI.get))
	router.HandleFunc("POST /api/v1/bookings/{booking_id}/demo-payment", bookingAccess.withUser(bookingAPI.demoPayment))
	router.HandleFunc("GET /api/v1/me", accountAccess.withUser(authAPI.profile))
	router.HandleFunc("GET /api/v1/me/bookings", accountAccess.withUser(bookingAPI.list))
	if auth != nil {
		router.HandleFunc("POST /api/v1/auth/register", authAPI.register)
		router.HandleFunc("POST /api/v1/auth/login", authAPI.login)
	}
	return router
}

func readJSON(w http.ResponseWriter, r *http.Request, target any) bool {
	decoder := json.NewDecoder(http.MaxBytesReader(w, r.Body, 16*1024))
	decoder.DisallowUnknownFields()
	return decoder.Decode(target) == nil && decoder.Decode(new(any)) == io.EOF
}

func writeServiceError(w http.ResponseWriter, err error, message string) {
	var invalid domain.ValidationError
	switch {
	case errors.As(err, &invalid):
		writeError(w, http.StatusBadRequest, invalid.Error())
	case errors.Is(err, domain.ErrInvalidCredentials):
		writeError(w, http.StatusUnauthorized, err.Error())
	case errors.Is(err, domain.ErrPropertyNotFound), errors.Is(err, domain.ErrRoomNotFound), errors.Is(err, domain.ErrBookingNotFound), errors.Is(err, domain.ErrUserNotFound):
		writeError(w, http.StatusNotFound, err.Error())
	case errors.Is(err, domain.ErrRoomUnavailable), errors.Is(err, domain.ErrIdempotencyConflict), errors.Is(err, domain.ErrPaymentState), errors.Is(err, domain.ErrEmailTaken):
		writeError(w, http.StatusConflict, err.Error())
	default:
		log.Printf("%s: %v", message, err)
		writeError(w, http.StatusInternalServerError, message)
	}
}

func writeError(w http.ResponseWriter, status int, message string) {
	writeJSON(w, status, map[string]string{"error": message})
}

func writeJSON(w http.ResponseWriter, status int, value any) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	if err := json.NewEncoder(w).Encode(value); err != nil {
		log.Printf("write response: %v", err)
	}
}
