// SPDX-License-Identifier: GPL-3.0-or-later

// Command mgem-share-portal is MGEM's part of the desktop portal for programs that share the screen,
// org.freedesktop.impl.portal.ScreenCast. It stands before Hyprland's own, which sends the pictures:
//
//	mgem-share-portal        the part itself, which D-Bus starts when the portal asks, and which ends with the bus or
//	                         with Hyprland
//	mgem-share-portal end    ends all that is shared, at the latest after a second. mgem-lock runs it before it locks
//
// The person chooses what is shared in apps/share.qml, before Hyprland's portal is asked for anything. That one wants
// to have a program of its own ask the person. It starts this one a second time, which hands on what was chosen.
//
// What is shared is in the menu bar for as long as this runs. When this ends, Hyprland's portal does too: its unit is
// bound to the one of this.
package main

import (
	"errors"
	"fmt"
	"os"
	"time"

	"mgem/helpers/internal/dbus"
	"mgem/helpers/internal/portal"
	"mgem/helpers/internal/sharing"
)

const interfaceName = "org.freedesktop.impl.portal.ScreenCast"

func main() {
	if err := run(os.Args[1:]); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}

func run(arguments []string) error {
	windows, asked := os.LookupEnv(windowList)
	switch {
	case asked:
		return handOn(windows, os.Stdout)
	case len(arguments) == 0:
		return serve()
	case len(arguments) == 1 && arguments[0] == "end":
		return endAll()
	}
	return errors.New("usage: mgem-share-portal [end]")
}

// How long the part may take to end all that is shared. It gives Hyprland's portal closing for that, so there is time
// left to answer. Tests shorten them.
var (
	ending  = 800 * time.Millisecond
	closing = 500 * time.Millisecond
	// settling is how long the portal may take to write what it keeps of a sharing that has ended.
	settling = 5 * time.Second
)

// endAll has the part end all, and ends Hyprland's portal itself where that fails: nothing may be shared after it.
func endAll() error {
	ended := make(chan error, 1)
	go func() {
		reply, err := sharing.Ask(ending, sharing.EndAll)
		if reply == nil && err == nil {
			// Without the part nobody knows of what Hyprland's portal still sends.
			stopHyprlands()
		}
		ended <- err
	}()
	var err error
	select {
	case err = <-ended:
	case <-time.After(ending):
		err = errors.New("the sharing of the screen has not ended in time")
	}
	if err != nil {
		stopHyprlands()
	}
	return err
}

func serve() error {
	part := &portal.Part{Name: sharing.Name, Other: hyprlandsName, Methods: map[string]portal.Method{
		"CreateSession":                    {Interface: interfaceName, Takes: "oosa{sv}", Guarded: true},
		"SelectSources":                    {Interface: interfaceName, Takes: "oosa{sv}", Guarded: true},
		"Start":                            {Interface: interfaceName, Takes: "oossa{sv}", Guarded: true},
		"Close":                            portal.Close,
		portal.SessionInterface + ".Close": portal.CloseSession,
		sharing.EndAll:                     {Interface: sharing.Interface},
		sharing.EndOf:                      {Interface: sharing.Interface, Takes: "s"},
		sharing.TakeChoice:                 {Interface: sharing.Interface},
	}, Facts: portal.Facts{Interface: interfaceName, Values: dbus.Dict{
		"AvailableSourceTypes": screens | windows,
		"AvailableCursorModes": hidden | embedded,
		"version":              uint32(6),
	}}}
	desk := newDesk(part, part.Send)
	defer desk.end()
	part.Take = func(calls []*dbus.Message) {
		for _, m := range calls {
			desk.take(m)
		}
	}
	part.Gone = func() { desk.endAll(false) }
	part.Lost = desk.lost
	part.Heard = desk.heard
	// One that runs already may send what an earlier part has had shared, which nobody knows of any longer. systemd
	// starts the one that goes with this only when this has its name.
	if runs, err := sharing.Runs(); err == nil && !runs {
		stopHyprlands()
	}
	return part.RunUntilTold()
}
