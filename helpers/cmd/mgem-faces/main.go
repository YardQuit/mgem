// SPDX-License-Identifier: GPL-3.0-or-later

// Command mgem-faces prints the pictures of accounts for a window to show: mgem-faces LOGIN...
// It is one JSON object, with the "drawing" and the "picture" of package face by the username. An account without a
// picture that can be shown is left out.
package main

import (
	"encoding/json"
	"errors"
	"fmt"
	"os"

	"mgem/helpers/internal/face"
)

func main() {
	found := map[string]face.Face{}
	for _, login := range os.Args[1:] {
		one, err := face.Of(login)
		if err == nil {
			found[login] = one
		} else if !errors.Is(err, os.ErrNotExist) {
			fmt.Fprintln(os.Stderr, "A picture is left out:", err)
		}
	}
	if err := json.NewEncoder(os.Stdout).Encode(found); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}
