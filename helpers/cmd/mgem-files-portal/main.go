// SPDX-License-Identifier: GPL-3.0-or-later

// Command mgem-files-portal is MGEM's part of the desktop portal for programs that ask for files or for a
// place to save one, org.freedesktop.impl.portal.FileChooser. apps/chooser.qml shows the window, one for each request.
//
// What a program sends is made fit to be shown here, and what the window answers is looked at again. A program is
// given what the person chose in the window and nothing else.
//
// D-Bus starts it when the portal asks, and it ends with the bus or with Hyprland.
package main

import (
	"fmt"
	"os"

	"mgem/helpers/internal/dbus"
	"mgem/helpers/internal/portal"
)

const (
	busName       = "org.freedesktop.impl.portal.desktop.mgem.files"
	interfaceName = "org.freedesktop.impl.portal.FileChooser"
)

func main() {
	if err := run(); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}

func run() error {
	method := portal.Method{Interface: interfaceName, Takes: "osssa{sv}", Guarded: true}
	part := &portal.Part{Name: busName, Methods: map[string]portal.Method{
		"OpenFile": method, "SaveFile": method, "SaveFiles": method, "Close": portal.Close,
	}}
	desk := newDesk(part.Send)
	defer desk.end()
	part.Take = func(calls []*dbus.Message) {
		for _, m := range calls {
			desk.take(m)
		}
	}
	part.Gone = desk.drop
	return part.RunUntilTold()
}
