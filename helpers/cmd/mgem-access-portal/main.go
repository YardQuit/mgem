// SPDX-License-Identifier: GPL-3.0-or-later

// Command mgem-access-portal is MGEM's part of the desktop portal for questions of the kind "May this
// program use the camera?", org.freedesktop.impl.portal.Access. apps/permission.qml shows them.
//
// The portal keeps the two answers that it is given, as a rule for good. So it is given one only when the
// person has pressed a button. Whatever else ends a question is an error, which refuses the program for
// this time and has the portal ask again the next.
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
	busName       = "org.freedesktop.impl.portal.desktop.mgem.access"
	interfaceName = "org.freedesktop.impl.portal.Access"
)

func main() {
	if err := run(); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}

func run() error {
	part := &portal.Part{Name: busName, Methods: map[string]portal.Method{
		"AccessDialog": {Interface: interfaceName, Takes: "osssssa{sv}", Guarded: true},
		"Close":        portal.Close,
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
