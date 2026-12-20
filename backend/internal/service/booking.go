package service

import (
	"context"

	"github.com/maket12/nomad-stay/backend/internal/domain"
)

type BookingRepository interface {
	ReserveRoom(ctx context.Context, userID, key, roomID string, stay domain.Stay) (domain.Booking, bool, error)
	BookingByID(ctx context.Context, userID, bookingID string) (domain.Booking, error)
	BookingsByUser(ctx context.Context, userID string) ([]domain.Booking, error)
	RecordPayment(ctx context.Context, userID, bookingID string, status domain.BookingStatus) (domain.Booking, error)
}

type Bookings struct {
	repository BookingRepository
}

func NewBookings(repository BookingRepository) *Bookings {
	return &Bookings{repository: repository}
}

func (s *Bookings) Reserve(ctx context.Context, userID, key, roomID string, request StayRequest) (domain.Booking, bool, error) {
	stay, err := request.stay()
	if err != nil {
		return domain.Booking{}, false, err
	}
	return s.repository.ReserveRoom(ctx, userID, key, roomID, stay)
}

func (s *Bookings) Get(ctx context.Context, userID, bookingID string) (domain.Booking, error) {
	return s.repository.BookingByID(ctx, userID, bookingID)
}

func (s *Bookings) List(ctx context.Context, userID string) ([]domain.Booking, error) {
	return s.repository.BookingsByUser(ctx, userID)
}

func (s *Bookings) DemoPayment(ctx context.Context, userID, bookingID, outcome string) (domain.Booking, error) {
	var status domain.BookingStatus
	switch outcome {
	case "success":
		status = domain.BookingConfirmed
	case "failure":
		status = domain.BookingPaymentFailed
	default:
		return domain.Booking{}, domain.ValidationError("outcome must be success or failure")
	}
	return s.repository.RecordPayment(ctx, userID, bookingID, status)
}
