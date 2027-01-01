// SPDX-License-Identifier: GPL-3.0-or-later

// What this program knows of Hyprland.

package main

import (
	"context"
	"encoding/json"
	"fmt"
	"os/exec"
	"time"
)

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
