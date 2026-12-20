package httpapi

import (
	"encoding/json"
	"fmt"
	"net/http"
	"testing"

	"github.com/maket12/nomad-stay/backend/internal/postgres"
	"github.com/maket12/nomad-stay/backend/internal/service"
)

func TestProfileWithPostgres(t *testing.T) {
	db := postgresTestDatabase(t)
	store := postgres.NewStore(db)
	auth, err := service.NewAuth(store, "local-test-signing-key-with-32-bytes")
	if err != nil {
		t.Fatal(err)
	}
	const demoToken = "local-demo-token"
	handler := NewRouter(service.NewCatalog(store), service.NewBookings(store), demoToken, "", auth)
	registerAndLogin := func(email string) (registeredUserResponse, string) {
		t.Helper()
		credentials := fmt.Sprintf(`{"email":%q,"password":"demo-password-123"}`, email)
		created := bookingHTTP(handler, http.MethodPost, "/api/v1/auth/register", "", "", credentials)
		if created.Code != http.StatusCreated {
			t.Fatalf("registration got %d: %s", created.Code, created.Body)
		}
		var user registeredUserResponse
		if err := json.Unmarshal(created.Body.Bytes(), &user); err != nil {
			t.Fatal(err)
		}
		loggedIn := bookingHTTP(handler, http.MethodPost, "/api/v1/auth/login", "", "", credentials)
		if loggedIn.Code != http.StatusOK {
			t.Fatalf("login got %d: %s", loggedIn.Code, loggedIn.Body)
		}
		var login loginResponse
		if err := json.Unmarshal(loggedIn.Body.Bytes(), &login); err != nil {
			t.Fatal(err)
		}
		return user, login.AccessToken
	}
	const profilePath = "/api/v1/me"
	const historyPath = profilePath + "/bookings"
	get := func(path, token string, output any) {
		t.Helper()
		response := bookingHTTP(handler, http.MethodGet, path, token, "", "")
		if response.Code != http.StatusOK || response.Header().Get("Cache-Control") != "no-store" {
			t.Fatalf("GET %s got %d: %s", path, response.Code, response.Body)
		}
		if err := json.Unmarshal(response.Body.Bytes(), output); err != nil {
			t.Fatal(err)
		}
	}
	readBookings := func(path, token string) []bookingResponse {
		t.Helper()
		var response struct {
			Items []bookingResponse `json:"items"`
		}
		get(path, token, &response)
		if response.Items == nil {
			t.Fatal("expected an array of bookings")
		}
		return response.Items
	}

	alice, aliceToken := registerAndLogin("alice@example.test")
	bob, bobToken := registerAndLogin("bob@example.test")
	for _, path := range []string{profilePath, historyPath} {
		for _, token := range []string{"", demoToken} {
			response := bookingHTTP(handler, http.MethodGet, path, token, "", "")
			if response.Code != http.StatusUnauthorized {
				t.Fatalf("GET %s without an account token got %d", path, response.Code)
			}
		}
	}
	if items := readBookings(historyPath, bobToken); len(items) != 0 {
		t.Fatalf("new account has %d bookings", len(items))
	}

	const bookingsPath = "/api/v1/bookings"
	const key = "90000000-0000-4000-8000-000000000001"
	aliceHold := bookingFromResponse(t, bookingHTTP(handler, http.MethodPost, bookingsPath, aliceToken, key,
		stayRequest(studioID, "2027-01-15", "2027-01-25")), http.StatusCreated)
	bobHold := bookingFromResponse(t, bookingHTTP(handler, http.MethodPost, bookingsPath, bobToken, key,
		stayRequest(balconyID, "2027-01-15", "2027-01-18")), http.StatusCreated)
	alicePaid := bookingFromResponse(t, demoPaymentHTTP(handler, aliceToken, aliceHold.BookingID, "success"), http.StatusOK)
	expireTestHold(t, db, bobHold.BookingID)
	bobExpired := bookingFromResponse(t, bookingHTTP(handler, http.MethodGet, bookingsPath+"/"+bobHold.BookingID, bobToken, "", ""), http.StatusOK)
	if alicePaid.Status != "confirmed" || bobExpired.Status != "expired" {
		t.Fatalf("unexpected test statuses: %s, %s", alicePaid.Status, bobExpired.Status)
	}

	for _, tt := range []struct {
		user    registeredUserResponse
		token   string
		otherID string
		booking bookingResponse
	}{
		{alice, aliceToken, bob.ID, alicePaid},
		{bob, bobToken, alice.ID, bobExpired},
	} {
		var profile map[string]string
		get(profilePath+"?user_id="+tt.otherID, tt.token, &profile)
		if len(profile) != 2 || profile["id"] != tt.user.ID || profile["email"] != tt.user.Email {
			t.Fatalf("unexpected profile: %+v", profile)
		}
		items := readBookings(historyPath+"?user_id="+tt.otherID, tt.token)
		if len(items) != 1 || items[0] != tt.booking {
			t.Fatalf("expected only own booking %+v, got %+v", tt.booking, items)
		}
	}
}
