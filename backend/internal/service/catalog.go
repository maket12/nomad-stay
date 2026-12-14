package service

import (
	"context"
	"strings"

	"github.com/maket12/nomad-stay/backend/internal/domain"
)

type CatalogRepository interface {
	SearchProperties(ctx context.Context, stay domain.Stay, city string) ([]domain.Property, error)
	PropertyForStay(ctx context.Context, stay domain.Stay, propertyID string) (domain.Property, error)
}

type Catalog struct {
	repository CatalogRepository
}

func NewCatalog(repository CatalogRepository) *Catalog {
	return &Catalog{repository: repository}
}

type StayRequest struct {
	CheckIn  string
	CheckOut string
	Guests   int
}

func (r StayRequest) stay() (domain.Stay, error) {
	return domain.NewStay(r.CheckIn, r.CheckOut, r.Guests)
}

type SearchFilters struct {
	MaxTotalPrice        *float64
	MinWiFiMbps          *int
	HasVerifiedWorkspace bool
}

type SearchQuery struct {
	City     string
	Currency string
	Stay     StayRequest
	Filters  SearchFilters
}

type SearchItem struct {
	domain.PropertySummary
	Room domain.Room
}

type SearchResult struct {
	Nights int
	Items  []SearchItem
}

type PropertyDetails struct {
	Property domain.Property
	Nights   int
}

func (s *Catalog) Search(ctx context.Context, query SearchQuery) (SearchResult, error) {
	city := strings.TrimSpace(query.City)
	if city == "" {
		return SearchResult{}, domain.ValidationError("city is required")
	}
	if query.Currency != "" && query.Currency != domain.CurrencyUSD {
		return SearchResult{}, domain.ValidationError("currency must be USD")
	}
	if query.Filters.MaxTotalPrice != nil && *query.Filters.MaxTotalPrice < 0 {
		return SearchResult{}, domain.ValidationError("max_total_price must be non-negative")
	}
	if query.Filters.MinWiFiMbps != nil && *query.Filters.MinWiFiMbps < 0 {
		return SearchResult{}, domain.ValidationError("min_wifi_mbps must be non-negative")
	}
	stay, err := query.Stay.stay()
	if err != nil {
		return SearchResult{}, err
	}

	properties, err := s.repository.SearchProperties(ctx, stay, city)
	if err != nil {
		return SearchResult{}, err
	}
	nights := stay.Nights()
	return SearchResult{Nights: nights, Items: searchItems(properties, query.Filters, nights)}, nil
}

func (s *Catalog) Details(ctx context.Context, propertyID string, request StayRequest) (PropertyDetails, error) {
	stay, err := request.stay()
	if err != nil {
		return PropertyDetails{}, err
	}
	property, err := s.repository.PropertyForStay(ctx, stay, propertyID)
	if err != nil {
		return PropertyDetails{}, err
	}
	return PropertyDetails{Property: property, Nights: stay.Nights()}, nil
}

func searchItems(properties []domain.Property, filters SearchFilters, nights int) []SearchItem {
	items := make([]SearchItem, 0)
	for _, entry := range properties {
		if len(entry.Rooms) == 0 {
			continue
		}

		metrics := entry.NomadMetrics
		if filters.MinWiFiMbps != nil && (metrics.WiFiDownloadMbps == nil || *metrics.WiFiDownloadMbps < *filters.MinWiFiMbps) {
			continue
		}
		if filters.HasVerifiedWorkspace && (metrics.HasVerifiedWorkspace == nil || !*metrics.HasVerifiedWorkspace) {
			continue
		}

		cheapest := entry.Rooms[0]
		for _, offer := range entry.Rooms[1:] {
			if offer.Rate.TotalCents(nights) < cheapest.Rate.TotalCents(nights) {
				cheapest = offer
			}
		}
		if filters.MaxTotalPrice != nil && float64(cheapest.Rate.TotalCents(nights))/100 > *filters.MaxTotalPrice {
			continue
		}

		items = append(items, SearchItem{PropertySummary: entry.PropertySummary, Room: cheapest})
	}
	return items
}
