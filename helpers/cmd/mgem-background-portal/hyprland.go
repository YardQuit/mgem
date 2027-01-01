// SPDX-License-Identifier: GPL-3.0-or-later

// What this program knows of Hyprland.

package main

import "mgem/helpers/internal/portal"

// window is what is read of a window: its class, and the process that made it.
type window struct {
	Class string
	Pid   int
}

// windows returns the windows that are open.
func windows() ([]window, error) {
	var open []window
	err := portal.AskHyprland(&open, "-j", "clients")
	return open, err
}
