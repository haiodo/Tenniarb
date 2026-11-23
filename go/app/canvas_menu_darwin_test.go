package app

import "testing"

func TestCtrlLeftMenu(t *testing.T) {
	for _, tt := range []struct {
		typ    uint64
		button int64
		flags  uint64
		want   bool
	}{
		{1, 0, 1 << 18, true},
		{1, 0, 0, false},
		{3, 1, 1 << 18, false},
		{10, 0, 1 << 18, false},
	} {
		if got := ctrlLeftMenu(tt.typ, tt.button, tt.flags); got != tt.want {
			t.Errorf("ctrlLeftMenu(%d, %d, %d) = %v, want %v", tt.typ, tt.button, tt.flags, got, tt.want)
		}
	}
}
