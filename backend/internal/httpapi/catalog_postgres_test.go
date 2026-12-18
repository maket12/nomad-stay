package httpapi

import (
	"database/sql"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"net/url"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestCatalogWithPostgres(t *testing.T) {
	handler := testRouter(postgresTestDatabase(t))
	t.Run("search and details agree on total price", func(t *testing.T) {
		var results searchResponse
		readCatalogJSON(t, handler, http.MethodPost, "/api/v1/properties/search", `{
			"city":"Ho Chi Minh City","check_in":"2027-01-15","check_out":"2027-01-25","guests":2,
			"filters":{"max_total_price":625,"min_wifi_mbps":50,"has_verified_workspace":true}
		}`, &results)

		if results.Meta.Nights != 10 || results.Meta.TotalFound != 1 || len(results.Items) != 1 {
			t.Fatalf("want 1 match for 10 nights, got %+v", results)
		}
		item := results.Items[0]
		if item.Title != "Saigon Work Studio" || !item.IsDemo || item.Pricing.FinalTotalPrice != 625 {
			t.Fatalf("want demo studio for 625 USD, got %+v", item)
		}
		if item.NomadMetrics.WiFiDownloadMbps == nil || *item.NomadMetrics.WiFiDownloadMbps != 115 {
			t.Fatalf("want the latest Wi-Fi measurement, got %+v", item.NomadMetrics)
		}

		var details propertyResponse
		path := "/api/v1/properties/" + item.PropertyID + "?check_in=2027-01-15&check_out=2027-01-25&guests=2"
		readCatalogJSON(t, handler, http.MethodGet, path, "", &details)
		for _, offer := range details.Rooms {
			if offer.RoomID == item.RoomID {
				if offer.Pricing != item.Pricing {
					t.Errorf("details price %+v differs from search price %+v", offer.Pricing, item.Pricing)
				}
				return
			}
		}
		t.Errorf("search room %s missing from details: %+v", item.RoomID, details.Rooms)
	})

	t.Run("checkout day does not need availability", func(t *testing.T) {
		const hotelID = "10000000-0000-4000-8000-000000000004"
		path := "/api/v1/properties/" + hotelID + "?check_in=2027-01-19&guests=2"
		var details propertyResponse
		readCatalogJSON(t, handler, http.MethodGet, path+"&check_out=2027-01-20", "", &details)
		if len(details.Rooms) != 1 {
			t.Fatalf("want 1 room when checking out before the busy night, got %d", len(details.Rooms))
		}

		readCatalogJSON(t, handler, http.MethodGet, path+"&check_out=2027-01-21", "", &details)
		if details.Rooms == nil || len(details.Rooms) != 0 {
			t.Errorf("want an empty list when the stay includes the busy night, got %+v", details.Rooms)
		}
	})
}

func readCatalogJSON(t *testing.T, handler http.Handler, method, path, body string, result any) {
	t.Helper()
	response := httptest.NewRecorder()
	handler.ServeHTTP(response, httptest.NewRequest(method, path, strings.NewReader(body)))
	if response.Code != http.StatusOK {
		t.Fatalf("%s %s: got status %d, want 200; response: %s", method, path, response.Code, response.Body)
	}
	if err := json.Unmarshal(response.Body.Bytes(), result); err != nil {
		t.Fatal(err)
	}
}

func postgresTestDatabase(t *testing.T) *sql.DB {
	t.Helper()
	databaseURL := os.Getenv("NOMADSTAY_TEST_DATABASE_URL")
	if databaseURL == "" {
		t.Skip("set NOMADSTAY_TEST_DATABASE_URL to run with PostgreSQL")
	}
	admin, err := sql.Open("pgx", databaseURL)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { admin.Close() })

	var schema string
	err = admin.QueryRow(`SELECT 'nomadstay_test_' || replace(gen_random_uuid()::text, '-', '')`).Scan(&schema)
	if err != nil {
		t.Fatal(err)
	}
	if _, err := admin.Exec(`CREATE SCHEMA ` + schema); err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() {
		if _, err := admin.Exec(`DROP SCHEMA ` + schema + ` CASCADE`); err != nil {
			t.Errorf("drop test schema: %v", err)
		}
	})

	dsn, err := url.Parse(databaseURL)
	if err != nil {
		t.Fatal(err)
	}
	options := dsn.Query()
	options.Set("search_path", schema)
	dsn.RawQuery = options.Encode()
	testDB, err := sql.Open("pgx", dsn.String())
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { testDB.Close() })

	for _, file := range []string{"sql/001_catalog.sql", "sql/002_bookings.sql", "sql/003_users.sql", "sql/seed.sql"} {
		script, err := os.ReadFile(filepath.Join("..", "..", file))
		if err != nil {
			t.Fatal(err)
		}
		if _, err := testDB.Exec(string(script)); err != nil {
			t.Fatalf("apply %s: %v", file, err)
		}
	}
	return testDB
}
