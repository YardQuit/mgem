// SPDX-License-Identifier: GPL-3.0-or-later

// Package sharing speaks to MGEM's part of the desktop portal for sharing the screen, which mgem-share-portal is.
package sharing

import (
	"fmt"
	"time"

	"mgem/helpers/internal/dbus"
	"mgem/helpers/internal/portal"
)

// Name is what the bus knows that part by, and Interface has what it does for MGEM's own programs.
const (
	Name      = "org.freedesktop.impl.portal.desktop.mgem.share"
	Interface = "org.mgem.Sharing"
)

// The methods of Interface. Each answers when what it ends has ended.
const (
	// EndAll ends all that is shared and every question for it, as the screen is being locked.
	EndAll = "EndAll"
	// EndOf ends all sessions of the program with an ID, also those in which nothing is shared yet, and has it ask the
	// next time, whatever the portal keeps for it. All without an ID have an empty one. What the portal keeps of a
	// sharing it writes when that ends, and has written by the time of the answer.
	EndOf = "EndOf"
	// TakeChoice returns what the person has just chosen, in the form that Choice of mgem-share-portal writes, for
	// what Hyprland's portal starts to ask. It is given once.
	TakeChoice = "TakeChoice"
)

// Runs reports whether the part runs.
func Runs() (bool, error) {
	bus, err := dbus.Session()
	if err != nil {
		return false, err
	}
	defer bus.Close()
	owner, err := ownerOn(bus)
	return owner != "", err
}

// ownerOn returns who has Name, or nothing where nobody has. Conn.Owner would start it.
func ownerOn(bus *dbus.Conn) (string, error) {
	reply, err := bus.Request(&dbus.Message{Destination: dbus.Bus, Path: "/org/freedesktop/DBus", Interface: dbus.Bus,
		Member: "GetNameOwner", Body: []any{Name}})
	if reply != nil && reply.Type == dbus.Error {
		return "", nil
	}
	if err != nil {
		return "", err
	}
	owner, _ := reply.Body[0].(string)
	return owner, nil
}

// Ask calls a method of Interface and waits no longer than patience for the answer. It is nil where the part does not
// run, which then shares nothing.
func Ask(patience time.Duration, member string, arguments ...any) (*dbus.Message, error) {
	bus, err := dbus.Session()
	if err != nil {
		return nil, err
	}
	defer bus.Close()
	bus.Patience = patience
	owner, err := ownerOn(bus)
	if owner == "" {
		return nil, err
	}
	reply, err := bus.Request(&dbus.Message{Destination: owner, Path: portal.Path, Interface: Interface, Member: member,
		Body: arguments})
	if err != nil {
		return nil, fmt.Errorf("the sharing of the screen: %w", err)
	}
	return reply, nil
}
