// SPDX-License-Identifier: GPL-3.0-or-later

// Command mgem-faces prints the pictures of accounts for a window to show: mgem-faces LOGIN...
// It is one JSON object, with the "drawing" and the "picture" of package face by the username. An account with another
// picture, which cannot be shown, has neither, and "other" is true. One without any is left out.
package main

import (
	"encoding/json"
	"errors"
	"fmt"
	"os"

	"mgem/helpers/internal/face"
)

// known is what is told of an account.
type known struct {
	face.Face
	Other bool `json:"other,omitempty"`
}

func main() {
	found := map[string]known{}
	for _, login := range os.Args[1:] {
		one, err := face.Of(login)
		if err == nil {
			found[login] = known{Face: one}
		} else if !errors.Is(err, os.ErrNotExist) {
			fmt.Fprintln(os.Stderr, "A picture cannot be shown:", err)
			found[login] = known{Other: true}
		}
	}
	if err := json.NewEncoder(os.Stdout).Encode(found); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}
