package domain

import "testing"

func TestStayCountsNights(t *testing.T) {
	stay, err := NewStay("2027-01-15", "2027-01-25", 2)
	if err != nil {
		t.Fatal(err)
	}
	if got := stay.Nights(); got != 10 {
		t.Errorf("nights = %d, want 10", got)
	}
}

func TestStayRejectsInvalidDatesAndGuests(t *testing.T) {
	tests := []struct {
		name     string
		checkIn  string
		checkOut string
		guests   int
	}{
		{"missing date", "", "2027-01-16", 1},
		{"impossible date", "2027-02-30", "2027-03-01", 1},
		{"same dates", "2027-01-15", "2027-01-15", 1},
		{"reverse dates", "2027-01-16", "2027-01-15", 1},
		{"no guests", "2027-01-15", "2027-01-16", 0},
	}

	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			_, err := NewStay(tt.checkIn, tt.checkOut, tt.guests)
			if err == nil {
				t.Fatal("expected invalid stay to be rejected")
			}
		})
	}
}
