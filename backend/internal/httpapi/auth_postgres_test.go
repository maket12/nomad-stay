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
	handler := NewRouter(service.NewCatalog(store), service.NewBookings(store), "", "", auth)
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
}
