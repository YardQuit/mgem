// SPDX-License-Identifier: GPL-3.0-or-later

// What this program knows of Hyprland.

package main

import (
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"time"

	"mgem/helpers/internal/lines"
)

// maxEvent is how long a line of Hyprland's events may be, with the title of a window in it.
const maxEvent = 1 << 17

// patience is how long hyprctl may take. A test shortens it.
var patience = 5 * time.Second

// window is what is read of a window: its class, and the process that made it.
type window struct {
	Class string
	Pid   int
}

// windows returns the windows that are open.
func windows() ([]window, error) {
	ctx, cancel := context.WithTimeout(context.Background(), patience)
	defer cancel()
	command := exec.CommandContext(ctx, "hyprctl", "-j", "clients")
	// Not to wait for what it has started, which keeps its output open.
	command.WaitDelay = time.Second
	out, err := command.Output()
	if err != nil {
		return nil, fmt.Errorf("hyprctl: %w", err)
	}
	return listed(out)
}

// listed reads what "hyprctl -j clients" prints.
func listed(list []byte) ([]window, error) {
	var open []window
	if err := json.Unmarshal(list, &open); err != nil {
		return nil, fmt.Errorf("hyprctl: %w", err)
	}
	return open, nil
}

// hyprlandEvents connects to where Hyprland says what happens.
func hyprlandEvents() (io.Reader, error) {
	session := os.Getenv("HYPRLAND_INSTANCE_SIGNATURE")
	if session == "" {
		return nil, fmt.Errorf("HYPRLAND_INSTANCE_SIGNATURE is not set")
	}
	return net.Dial("unix", filepath.Join(os.Getenv("XDG_RUNTIME_DIR"), "hypr", session, ".socket2.sock"))
}

// follow calls changed whenever a window opens or closes, until the events end.
func follow(events io.Reader, changed func()) {
	said := make(chan string)
	go lines.Read(events, maxEvent, said)
	for line := range said {
		if strings.HasPrefix(line, "openwindow>>") || strings.HasPrefix(line, "closewindow>>") {
			changed()
		}
	}
}
