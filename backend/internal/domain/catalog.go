package domain

import (
	"errors"
	"time"
)

const CurrencyUSD = "USD"

var ErrPropertyNotFound = errors.New("property not found")

type PropertySummary struct {
	PropertyID   string
	Title        string
	City         string
	PropertyType string
	IsDemo       bool
	NomadMetrics NomadMetrics
}

type Property struct {
	PropertySummary
	Description string
	Rooms       []Room
}

type NomadMetrics struct {
	WiFiDownloadMbps     *int
	LastVerifiedAt       *time.Time
	WiFiSource           *string
	HasVerifiedWorkspace *bool
}

type Room struct {
	RoomID   string
	Name     string
	Capacity int
	Rate     Rate
}

type Rate struct {
	NightlyCents           int64
	FeesCents              int64
	PayAtPropertyCents     int64
	RefundableDepositCents int64
}

func (r Rate) TotalCents(nights int) int64 {
	return int64(nights)*r.NightlyCents + r.FeesCents
}

func (r Rate) PayableNowCents(nights int) int64 {
	return r.TotalCents(nights) - r.PayAtPropertyCents
}
