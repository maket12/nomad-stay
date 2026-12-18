package main

import (
	"context"
	"database/sql"
	"fmt"
	"log"
	"net/http"
	"os"
	"time"

	"github.com/maket12/nomad-stay/backend/internal/httpapi"
	"github.com/maket12/nomad-stay/backend/internal/postgres"
	"github.com/maket12/nomad-stay/backend/internal/service"
)

const localDatabaseURL = "postgres://nomadstay:nomadstay@127.0.0.1:5432/nomadstay?sslmode=disable"

func main() {
	if err := run(); err != nil {
		log.Fatal(err)
	}
}

func run() error {
	databaseURL := os.Getenv("DATABASE_URL")
	if databaseURL == "" {
		databaseURL = localDatabaseURL
	}
	db, err := sql.Open("pgx", databaseURL)
	if err != nil {
		return fmt.Errorf("open database: %w", err)
	}
	defer db.Close()

	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	err = db.PingContext(ctx)
	cancel()
	if err != nil {
		return fmt.Errorf("connect to database: %w", err)
	}

	addr := os.Getenv("HTTP_ADDR")
	if addr == "" {
		addr = "127.0.0.1:8080"
	}
	store := postgres.NewStore(db)
	var auth *service.Auth
	if secret := os.Getenv("AUTH_JWT_SECRET"); secret != "" {
		auth, err = service.NewAuth(store, secret)
		if err != nil {
			return err
		}
	}
	handler := httpapi.NewRouter(
		service.NewCatalog(store), service.NewBookings(store),
		os.Getenv("NOMADSTAY_DEMO_TOKEN_1"), os.Getenv("NOMADSTAY_DEMO_TOKEN_2"),
		auth,
	)
	server := http.Server{
		Addr:              addr,
		Handler:           handler,
		ReadHeaderTimeout: 5 * time.Second,
		ReadTimeout:       10 * time.Second,
		WriteTimeout:      10 * time.Second,
	}
	log.Printf("NomadStay API listening on %s", addr)
	return server.ListenAndServe()
}
