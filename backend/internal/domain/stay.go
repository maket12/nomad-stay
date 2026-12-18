package domain

import "time"

const DateLayout = "2006-01-02"

type ValidationError string

func (e ValidationError) Error() string { return string(e) }

type Stay struct {
	CheckIn  time.Time
	CheckOut time.Time
	Guests   int
}

func NewStay(checkInText, checkOutText string, guests int) (Stay, error) {
	checkIn, err := time.Parse(DateLayout, checkInText)
	if err != nil || checkIn.Year() == 0 {
		return Stay{}, ValidationError("check_in must be a date in YYYY-MM-DD format")
	}

	checkOut, err := time.Parse(DateLayout, checkOutText)
	if err != nil || checkOut.Year() == 0 {
		return Stay{}, ValidationError("check_out must be a date in YYYY-MM-DD format")
	}
	if !checkOut.After(checkIn) {
		return Stay{}, ValidationError("check_out must be after check_in")
	}
	if guests < 1 {
		return Stay{}, ValidationError("guests must be a positive integer")
	}

	return Stay{CheckIn: checkIn, CheckOut: checkOut, Guests: guests}, nil
}

func (s Stay) Nights() int {
	return int((s.CheckOut.Unix() - s.CheckIn.Unix()) / 86400)
}
