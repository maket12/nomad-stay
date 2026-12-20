package httpapi

import (
	"encoding/json"
	"errors"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/golang-jwt/jwt/v5"
	"github.com/maket12/nomad-stay/backend/internal/postgres"
	"github.com/maket12/nomad-stay/backend/internal/service"
)

func TestAuthWithPostgres(t *testing.T) {
	db := postgresTestDatabase(t)
	store := postgres.NewStore(db)
	const secret = "local-test-signing-key-with-32-bytes"
	auth, err := service.NewAuth(store, secret)
	if err != nil {
		t.Fatal(err)
	}
	const demoToken = "local-demo-token"
	handler := NewRouter(service.NewCatalog(store), service.NewBookings(store), demoToken, "", auth)
	post := func(route, body string, status int) *httptest.ResponseRecorder {
		t.Helper()
		req := httptest.NewRequest(http.MethodPost, "/api/v1/auth/"+route, strings.NewReader(body))
		rec := httptest.NewRecorder()
		handler.ServeHTTP(rec, req)
		if rec.Code != status {
			t.Fatalf("%s returned %d, want %d", route, rec.Code, status)
		}
		return rec
	}

	const credentials = `{"email":"Alice@example.test","password":"demo-password-123"}`
	created := post("register", credentials, http.StatusCreated)
	var user registeredUserResponse
	if err := json.Unmarshal(created.Body.Bytes(), &user); err != nil {
		t.Fatal(err)
	}
	if user.ID == "" || user.Email != "alice@example.test" || strings.Contains(created.Body.String(), "password") {
		t.Fatal("unexpected registration response")
	}
	var hash string
	if err := db.QueryRow("SELECT password_hash FROM users WHERE id = $1", user.ID).Scan(&hash); err != nil {
		t.Fatal(err)
	}
	if hash == "" || hash == "demo-password-123" {
		t.Fatal("expected a stored password hash")
	}

	post("register", `{"email":"alice@example.test","password":"another-password"}`, http.StatusConflict)
	post("register", `{"email":"invalid","password":"demo-password-123"}`, http.StatusBadRequest)
	post("register", `{"email":"new@example.test","password":"short"}`, http.StatusBadRequest)
	post("register", `{"email":"new@example.test","password":"demo-password-123\u0000"}`, http.StatusBadRequest)
	post("login", `{"email":"alice@example.test","password":"demo-password-123\u0000"}`, http.StatusUnauthorized)

	wrong := post("login", `{"email":"alice@example.test","password":"wrong-password"}`, http.StatusUnauthorized)
	missing := post("login", `{"email":"missing@example.test","password":"wrong-password"}`, http.StatusUnauthorized)
	if wrong.Body.String() != missing.Body.String() {
		t.Fatal("login errors should be identical")
	}

	loggedIn := post("login", credentials, http.StatusOK)
	var login loginResponse
	if err := json.Unmarshal(loggedIn.Body.Bytes(), &login); err != nil {
		t.Fatal(err)
	}
	if login.TokenType != "Bearer" || login.ExpiresIn != 3600 || loggedIn.Header().Get("Cache-Control") != "no-store" {
		t.Fatal("unexpected token response")
	}

	signingKey := func(*jwt.Token) (any, error) { return []byte(secret), nil }
	methods := jwt.WithValidMethods([]string{"HS256"})
	claims := &jwt.RegisteredClaims{}
	token, err := jwt.ParseWithClaims(login.AccessToken, claims, signingKey, methods, jwt.WithIssuer("nomadstay"), jwt.WithExpirationRequired())
	if err != nil || !token.Valid || claims.Subject != user.ID ||
		claims.IssuedAt == nil || claims.ExpiresAt.Sub(claims.IssuedAt.Time) != time.Hour {
		t.Fatalf("invalid token or claims: %v", err)
	}
	_, err = jwt.Parse(login.AccessToken, signingKey, methods, jwt.WithTimeFunc(func() time.Time {
		return claims.ExpiresAt.Add(time.Second)
	}))
	if !errors.Is(err, jwt.ErrTokenExpired) {
		t.Fatalf("token accepted after expiry: %v", err)
	}

	const otherCredentials = `{"email":"bob@example.test","password":"another-password"}`
	post("register", otherCredentials, http.StatusCreated)
	var otherLogin loginResponse
	if err := json.Unmarshal(post("login", otherCredentials, http.StatusOK).Body.Bytes(), &otherLogin); err != nil {
		t.Fatal(err)
	}

	const bookingsPath = "/api/v1/bookings"
	const key = "90000000-0000-4000-8000-000000000001"
	body := stayRequest(studioID, "2027-01-15", "2027-01-25")
	held := bookingFromResponse(t, bookingHTTP(handler, http.MethodPost, bookingsPath, login.AccessToken, key, body), http.StatusCreated)
	var ownerID string
	if err := db.QueryRow("SELECT user_id FROM bookings WHERE id = $1", held.BookingID).Scan(&ownerID); err != nil {
		t.Fatal(err)
	}
	if ownerID != user.ID {
		t.Fatalf("booking owner = %q, want %q", ownerID, user.ID)
	}

	path := bookingsPath + "/" + held.BookingID
	for _, otherToken := range []string{otherLogin.AccessToken, demoToken} {
		bookingFromResponse(t, bookingHTTP(handler, http.MethodGet, path, otherToken, "", ""), http.StatusNotFound)
		bookingFromResponse(t, demoPaymentHTTP(handler, otherToken, held.BookingID, "success"), http.StatusNotFound)
	}
	expiredToken, err := jwt.NewWithClaims(jwt.SigningMethodHS256, jwt.RegisteredClaims{
		Issuer:    claims.Issuer,
		Subject:   claims.Subject,
		ExpiresAt: jwt.NewNumericDate(time.Now().Add(-time.Hour)),
	}).SignedString([]byte(secret))
	if err != nil {
		t.Fatal(err)
	}
	for _, invalidToken := range []string{"unknown-token", expiredToken} {
		response := bookingHTTP(handler, http.MethodGet, path, invalidToken, "", "")
		if response.Code != http.StatusUnauthorized || response.Header().Get("WWW-Authenticate") != "Bearer" {
			t.Fatalf("invalid bearer token got %d: %s", response.Code, response.Body)
		}
	}
	bookingFromResponse(t, bookingHTTP(handler, http.MethodGet, path, login.AccessToken, "", ""), http.StatusOK)
	paid := bookingFromResponse(t, demoPaymentHTTP(handler, login.AccessToken, held.BookingID, "success"), http.StatusOK)
	if paid.Status != "confirmed" {
		t.Fatalf("payment status = %q, want confirmed", paid.Status)
	}

	demo := bookingFromResponse(t, bookingHTTP(handler, http.MethodPost, bookingsPath, demoToken, key,
		stayRequest(balconyID, "2027-02-01", "2027-02-03")), http.StatusCreated)
	bookingFromResponse(t, bookingHTTP(handler, http.MethodGet, bookingsPath+"/"+demo.BookingID, demoToken, "", ""), http.StatusOK)
}
