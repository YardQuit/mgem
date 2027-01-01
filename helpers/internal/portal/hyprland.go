// SPDX-License-Identifier: GPL-3.0-or-later

// What this package knows of Hyprland.

package portal

import (
	"errors"
	"io"
	"net"
	"os"
	"path/filepath"
	"strings"

	"mgem/helpers/internal/lines"
)

// maxEvent is how long a line of Hyprland's events may be, with the title of a window in it.
const maxEvent = 1 << 17

// hyprlandEvents connects to where Hyprland says what happens.
func hyprlandEvents() (io.Reader, error) {
	session := os.Getenv("HYPRLAND_INSTANCE_SIGNATURE")
	if session == "" {
		return nil, errors.New("HYPRLAND_INSTANCE_SIGNATURE is not set")
	}
	return net.Dial("unix", filepath.Join(os.Getenv("XDG_RUNTIME_DIR"), "hypr", session, ".socket2.sock"))
}

// follow calls changed, unless it is nil, whenever a window opens or closes, until the events end.
func follow(events io.Reader, changed func()) {
	said := make(chan string)
	go lines.Read(events, maxEvent, said)
	for line := range said {
		if changed != nil && (strings.HasPrefix(line, "openwindow>>") || strings.HasPrefix(line, "closewindow>>")) {
			changed()
		}
	}
}
