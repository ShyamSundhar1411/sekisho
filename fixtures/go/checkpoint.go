// Package checkpoint is a tiny module sekisho runs its Go checks against.
package checkpoint

import (
	"errors"
	"fmt"
)

// ErrNoName is returned for a traveller without a name.
var ErrNoName = errors.New("traveller needs a name")

// Pass lets a traveller through the checkpoint only with papers.
func Pass(traveller string, papers bool) (string, error) {
	if traveller == "" {
		return "", ErrNoName
	}
	if papers {
		return fmt.Sprintf("%s may pass", traveller), nil
	}
	return fmt.Sprintf("%s is turned back", traveller), nil
}
