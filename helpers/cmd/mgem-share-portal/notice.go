// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"fmt"
	"os"
	"strings"

	"mgem/helpers/internal/dbus"
)

// tellEnded shows a notice that says what has ended, once the screen is open again: under the lock it would only go
// into the list. Who comes back to a meeting would else not know that nobody sees the screen any longer.
func tellEnded(ended []entry) {
	unlocked()
	var lines []string
	for _, one := range ended {
		lines = append(lines, one.Who+": "+one.What)
	}
	lines = append(lines, "It ends when the screen is locked, and when another person takes over the computer.")
	if err := notify("The screen is no longer shared", strings.Join(lines, "\n")); err != nil {
		fmt.Fprintln(os.Stderr, "the notice:", err)
	}
}

func notify(title, text string) error {
	const name = "org.freedesktop.Notifications"
	bus, err := dbus.Session()
	if err != nil {
		return err
	}
	defer bus.Close()
	owner, err := bus.Owner(name)
	if err != nil {
		return err
	}
	// The text of a notice can have markup, and the title of a window is none.
	text = strings.NewReplacer("&", "&amp;", "<", "&lt;", ">", "&gt;").Replace(text)
	_, err = bus.Request(&dbus.Message{Destination: owner, Path: "/org/freedesktop/Notifications", Interface: name,
		Member: "Notify", Body: []any{"Sharing", uint32(0), "", title, text, []string{}, dbus.Dict{}, int32(-1)}})
	return err
}
