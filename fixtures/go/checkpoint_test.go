package checkpoint

import (
	"errors"
	"sync"
	"testing"
)

func TestPass(t *testing.T) {
	tests := []struct {
		traveller string
		papers    bool
		want      string
	}{
		{"Basho", true, "Basho may pass"},
		{"Basho", false, "Basho is turned back"},
	}
	for _, tt := range tests {
		got, err := Pass(tt.traveller, tt.papers)
		if err != nil || got != tt.want {
			t.Errorf("Pass(%q, %v) = %q, %v; want %q", tt.traveller, tt.papers, got, err, tt.want)
		}
	}
}

func TestPassNeedsAName(t *testing.T) {
	if _, err := Pass("", true); !errors.Is(err, ErrNoName) {
		t.Errorf("Pass(\"\", true) error = %v; want ErrNoName", err)
	}
}

// Concurrent calls give go test -race something to look at.
func TestPassConcurrently(t *testing.T) {
	var wg sync.WaitGroup
	for range 8 {
		wg.Add(1)
		go func() {
			defer wg.Done()
			if _, err := Pass("Basho", true); err != nil {
				t.Error(err)
			}
		}()
	}
	wg.Wait()
}
