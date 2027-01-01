// SPDX-License-Identifier: GPL-3.0-or-later

// Command mgem-screenshot-portal is MGEM's part of the desktop portal for programs that ask for a
// picture of the screen or for a colour from it, org.freedesktop.impl.portal.Screenshot. It has
// mgem-screenshot do the taking.
//
// The person chooses what is in the picture, and sees which program gets it, unless they have
// allowed that program to take pictures by itself. The portal asks them that, and keeps the answer.
//
// A picture is for the program that asked. It is in memory, in a folder that only the person can
// read, until the program deletes it, until there are eight newer ones, or until this program ends.
// A program in a sandbox cannot delete it.
//
// D-Bus starts it when the portal asks, and it ends with the bus or with Hyprland.
package main

import (
	"fmt"
	"os"
	"os/signal"
	"syscall"

	"mgem/helpers/internal/dbus"
	"mgem/helpers/internal/portal"
)

const (
	busName       = "org.freedesktop.impl.portal.desktop.mgem.screenshot"
	interfaceName = "org.freedesktop.impl.portal.Screenshot"
	properties    = "org.freedesktop.DBus.Properties"
)

func main() {
	if err := run(); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}

func run() error {
	part := &portal.Part{Name: busName, Methods: map[string]portal.Method{
		"Screenshot": {Interface: interfaceName, Takes: "ossa{sv}", Guarded: true},
		"PickColor":  {Interface: interfaceName, Takes: "ossa{sv}", Guarded: true},
		"Close":      portal.Close,
		"Get":        {Interface: properties, Takes: "ss"},
		"GetAll":     {Interface: properties, Takes: "s"},
	}}
	desk := newDesk(part.Send)
	defer desk.end()
	part.Take = func(calls []*dbus.Message) {
		for _, m := range calls {
			desk.take(m)
		}
	}
	part.Gone = desk.drop
	told := make(chan os.Signal, 1)
	signal.Notify(told, syscall.SIGTERM, syscall.SIGINT, syscall.SIGHUP)
	ended := make(chan error, 1)
	go func() { ended <- part.Run() }()
	select {
	case err := <-ended:
		return err
	case <-told:
		return nil
	}
}
