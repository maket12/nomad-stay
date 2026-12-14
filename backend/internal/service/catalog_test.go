package service

import (
	"testing"

	"github.com/maket12/nomad-stay/backend/internal/domain"
)

func TestSearchUsesCheapestRoomWithinBudget(t *testing.T) {
	properties := []domain.Property{
		{
			PropertySummary: domain.PropertySummary{PropertyID: "property-a"},
			Rooms: []domain.Room{
				{RoomID: "premium", Rate: domain.Rate{NightlyCents: 74000}},
				{RoomID: "studio", Rate: domain.Rate{NightlyCents: 62500}},
			},
		},
		{
			PropertySummary: domain.PropertySummary{PropertyID: "property-b"},
			Rooms:           []domain.Room{{Rate: domain.Rate{NightlyCents: 62600}}},
		},
		{PropertySummary: domain.PropertySummary{PropertyID: "property-c"}},
	}
	maxPrice := 625.0
	items := searchItems(properties, SearchFilters{MaxTotalPrice: &maxPrice}, 1)
	if len(items) != 1 {
		t.Fatalf("got %d results, want 1", len(items))
	}
	if items[0].PropertyID != "property-a" || items[0].Room.RoomID != "studio" {
		t.Errorf("got property %q and room %q, want property-a and studio", items[0].PropertyID, items[0].Room.RoomID)
	}
}

func TestSearchRequiresKnownWiFiAndWorkspaceWhenFiltered(t *testing.T) {
	minSpeed, slowSpeed := 50, 20
	workspaceYes, workspaceNo := true, false
	availableProperty := func(id string, speed *int, workspace *bool) domain.Property {
		return domain.Property{
			PropertySummary: domain.PropertySummary{
				PropertyID:   id,
				NomadMetrics: domain.NomadMetrics{WiFiDownloadMbps: speed, HasVerifiedWorkspace: workspace},
			},
			Rooms: []domain.Room{{RoomID: "studio", Rate: domain.Rate{NightlyCents: 10000}}},
		}
	}
	properties := []domain.Property{
		availableProperty("match", &minSpeed, &workspaceYes),
		availableProperty("unknown-wifi", nil, &workspaceYes),
		availableProperty("slow-wifi", &slowSpeed, &workspaceYes),
		availableProperty("unknown-workspace", &minSpeed, nil),
		availableProperty("no-workspace", &minSpeed, &workspaceNo),
	}

	if items := searchItems(properties, SearchFilters{}, 1); len(items) != 5 {
		t.Fatalf("unfiltered results = %d, want 5", len(items))
	}
	items := searchItems(properties, SearchFilters{MinWiFiMbps: &minSpeed, HasVerifiedWorkspace: true}, 1)
	if len(items) != 1 || items[0].PropertyID != "match" {
		t.Errorf("filtered results = %+v, want only match", items)
	}
}
