package httpapi

import (
	"database/sql"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"
)

const (
	studioID  = "20000000-0000-4000-8000-000000000001"
	balconyID = "20000000-0000-4000-8000-000000000002"
)

func TestBookingsWithPostgres(t *testing.T) {
	db := postgresTestDatabase(t)
	t.Setenv("NOMADSTAY_DEMO_TOKEN_1", "demo-token-1")
	t.Setenv("NOMADSTAY_DEMO_TOKEN_2", "demo-token-2")
	handler := testRouter(db)

	t.Run("one hold for overlapping requests, then rebook after expiry", func(t *testing.T) {
		const bookingPath = "/api/v1/bookings"
		body := stayRequest(studioID, "2027-01-15", "2027-01-25")
		const key = "90000000-0000-4000-8000-000000000001"
		winner, loser := parallelBookings(handler,
			bookingAttempt{token: "demo-token-1", key: key, body: body},
			bookingAttempt{token: "demo-token-2", key: key, body: body},
		)
		if winner.response.Code == http.StatusConflict {
			winner, loser = loser, winner
		}
		held := bookingFromResponse(t, winner.response, http.StatusCreated)
		if loser.response.Code != http.StatusConflict {
			t.Fatalf("concurrent request got %d, want 409: %s", loser.response.Code, loser.response.Body)
		}
		var databaseTime time.Time
		if err := db.QueryRow(`SELECT statement_timestamp()`).Scan(&databaseTime); err != nil {
			t.Fatal(err)
		}
		remaining := held.HoldExpiresAt.Sub(databaseTime)
		if held.Status != "pending_payment" || held.Pricing.FinalTotalPrice != 625 ||
			remaining <= 14*time.Minute || remaining > 15*time.Minute {
			t.Fatalf("unexpected hold: %+v, time left: %s", held, remaining)
		}

		if _, err := db.Exec(`UPDATE rooms SET nightly_price_cents = 6000 WHERE id = $1`, studioID); err != nil {
			t.Fatal(err)
		}
		retry := bookingHTTP(handler, http.MethodPost, bookingPath, winner.token, winner.key, body)
		replayed := bookingFromResponse(t, retry, http.StatusOK)
		if replayed.BookingID != held.BookingID || !replayed.HoldExpiresAt.Equal(held.HoldExpiresAt) || replayed.Pricing != held.Pricing {
			t.Fatalf("retry changed the booking: %+v", replayed)
		}

		changed := stayRequest(balconyID, "2027-01-15", "2027-01-25")
		conflict := bookingHTTP(handler, http.MethodPost, bookingPath, winner.token, winner.key, changed)
		if conflict.Code != http.StatusConflict {
			t.Fatalf("reused key with a different room got %d, want 409", conflict.Code)
		}

		detailsPath := bookingPath + "/" + held.BookingID
		if response := bookingHTTP(handler, http.MethodGet, detailsPath, loser.token, "", ""); response.Code != http.StatusNotFound {
			t.Fatalf("foreign booking got %d, want 404", response.Code)
		}

		var details propertyResponse
		const propertyPath = "/api/v1/properties/10000000-0000-4000-8000-000000000001"
		readCatalogJSON(t, handler, http.MethodGet, propertyPath+"?check_in=2027-01-15&check_out=2027-01-25&guests=2", "", &details)
		if len(details.Rooms) != 1 || details.Rooms[0].RoomID != balconyID {
			t.Fatalf("catalog still offers the reserved room: %+v", details.Rooms)
		}

		expireTestHold(t, db, held.BookingID)
		expired := bookingFromResponse(t, bookingHTTP(handler, http.MethodGet, detailsPath, winner.token, "", ""), http.StatusOK)
		if expired.Status != "expired" {
			t.Fatalf("owner sees status %q, want expired", expired.Status)
		}
		latePayment := demoPaymentHTTP(handler, winner.token, held.BookingID, "success")
		if latePayment.Code != http.StatusConflict {
			t.Fatalf("payment after expiry got %d, want 409: %s", latePayment.Code, latePayment.Body)
		}
		rebooked := bookingFromResponse(t, bookingHTTP(handler, http.MethodPost, bookingPath, loser.token, loser.key, body), http.StatusCreated)
		if rebooked.BookingID == held.BookingID || rebooked.Pricing.FinalTotalPrice != 645 {
			t.Fatalf("second user did not get a new hold at the current price: %+v", rebooked)
		}
	})

	t.Run("a shared key cannot create two bookings for different rooms", func(t *testing.T) {
		const token = "demo-token-1"
		const key = "90000000-0000-4000-8000-000000000005"
		first, second := parallelBookings(handler,
			bookingAttempt{token: token, key: key, body: stayRequest(studioID, "2027-02-14", "2027-02-17")},
			bookingAttempt{token: token, key: key, body: stayRequest(balconyID, "2027-02-14", "2027-02-17")},
		)
		if first.response.Code == http.StatusConflict {
			first, second = second, first
		}
		bookingFromResponse(t, first.response, http.StatusCreated)
		if second.response.Code != http.StatusConflict {
			t.Fatalf("same key with a different room got %d, want 409: %s", second.response.Code, second.response.Body)
		}
	})

	t.Run("success keeps the room booked and rejects a conflicting retry", func(t *testing.T) {
		const bookingPath = "/api/v1/bookings"
		body := stayRequest(studioID, "2027-02-01", "2027-02-04")
		request := bookingHTTP(handler, http.MethodPost, bookingPath, "demo-token-1", "90000000-0000-4000-8000-000000000002", body)
		held := bookingFromResponse(t, request, http.StatusCreated)
		if response := demoPaymentHTTP(handler, "demo-token-2", held.BookingID, "success"); response.Code != http.StatusNotFound {
			t.Fatalf("payment for a foreign booking got %d, want 404", response.Code)
		}
		paid := bookingFromResponse(t, demoPaymentHTTP(handler, "demo-token-1", held.BookingID, "success"), http.StatusOK)
		if paid.Status != "confirmed" || paid.Pricing != held.Pricing {
			t.Fatalf("unexpected result after payment: %+v", paid)
		}
		expireTestHold(t, db, held.BookingID)
		retry := bookingFromResponse(t, demoPaymentHTTP(handler, "demo-token-1", held.BookingID, "success"), http.StatusOK)
		if retry.Status != "confirmed" {
			t.Fatalf("confirmed booking changed to %q after retry", retry.Status)
		}
		if response := demoPaymentHTTP(handler, "demo-token-1", held.BookingID, "failure"); response.Code != http.StatusConflict {
			t.Fatalf("conflicting payment got %d, want 409", response.Code)
		}
		overlap := bookingHTTP(handler, http.MethodPost, bookingPath, "demo-token-2", "90000000-0000-4000-8000-000000000002", body)
		if overlap.Code != http.StatusConflict {
			t.Fatalf("overlap with confirmed booking got %d, want 409", overlap.Code)
		}
		nextStay := stayRequest(studioID, "2027-02-04", "2027-02-06")
		adjacent := bookingHTTP(handler, http.MethodPost, bookingPath, "demo-token-2", "90000000-0000-4000-8000-000000000003", nextStay)
		bookingFromResponse(t, adjacent, http.StatusCreated)
	})

	t.Run("failure releases the room", func(t *testing.T) {
		const bookingPath = "/api/v1/bookings"
		body := stayRequest(studioID, "2027-02-10", "2027-02-12")
		const key = "90000000-0000-4000-8000-000000000004"
		request := bookingHTTP(handler, http.MethodPost, bookingPath, "demo-token-1", key, body)
		held := bookingFromResponse(t, request, http.StatusCreated)

		failed := bookingFromResponse(t, demoPaymentHTTP(handler, "demo-token-1", held.BookingID, "failure"), http.StatusOK)
		if failed.Status != "payment_failed" {
			t.Fatalf("status = %q, want payment_failed", failed.Status)
		}
		otherUser := bookingHTTP(handler, http.MethodPost, bookingPath, "demo-token-2", key, body)
		bookingFromResponse(t, otherUser, http.StatusCreated)
	})
}

type bookingAttempt struct {
	token    string
	key      string
	body     string
	response *httptest.ResponseRecorder
}

func parallelBookings(handler http.Handler, first, second bookingAttempt) (bookingAttempt, bookingAttempt) {
	start := make(chan struct{})
	results := make(chan bookingAttempt, 2)
	for _, attempt := range []bookingAttempt{first, second} {
		go func() {
			<-start
			attempt.response = bookingHTTP(handler, http.MethodPost, "/api/v1/bookings", attempt.token, attempt.key, attempt.body)
			results <- attempt
		}()
	}
	close(start)
	return <-results, <-results
}

func stayRequest(roomID, checkIn, checkOut string) string {
	return fmt.Sprintf(`{"room_id":%q,"check_in":%q,"check_out":%q,"guests":2}`, roomID, checkIn, checkOut)
}

func bookingHTTP(handler http.Handler, method, path, token, key, body string) *httptest.ResponseRecorder {
	request := httptest.NewRequest(method, path, strings.NewReader(body))
	request.Header.Set("Authorization", "Bearer "+token)
	request.Header.Set("Idempotency-Key", key)
	response := httptest.NewRecorder()
	handler.ServeHTTP(response, request)
	return response
}

func demoPaymentHTTP(handler http.Handler, token, id, outcome string) *httptest.ResponseRecorder {
	path := "/api/v1/bookings/" + id + "/demo-payment"
	return bookingHTTP(handler, http.MethodPost, path, token, "", `{"outcome":"`+outcome+`"}`)
}

func expireTestHold(t *testing.T, db *sql.DB, id string) {
	t.Helper()
	_, err := db.Exec(`UPDATE bookings SET hold_expires_at = statement_timestamp() - interval '1 second' WHERE id = $1`, id)
	if err != nil {
		t.Fatal(err)
	}
}

func bookingFromResponse(t *testing.T, response *httptest.ResponseRecorder, status int) bookingResponse {
	t.Helper()
	if response.Code != status {
		t.Fatalf("got status %d, want %d: %s", response.Code, status, response.Body)
	}
	var result bookingResponse
	if err := json.Unmarshal(response.Body.Bytes(), &result); err != nil {
		t.Fatal(err)
	}
	return result
}
