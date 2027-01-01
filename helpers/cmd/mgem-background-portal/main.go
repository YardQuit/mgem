// SPDX-License-Identifier: GPL-3.0-or-later

// Command mgem-background-portal is MGEM's part of the desktop portal for programs that go on
// without a window, org.freedesktop.impl.portal.Background, such as a backup program with a
// schedule. The portal asks the person, with another part, whether a program may do so. This
// one says which programs have a window, and lets every program run that the person has not
// refused. The portal ends a refused one that has no window, so where the program of a window
// cannot be told, this one does not say which have one.
//
// D-Bus starts it when the portal asks, and it ends with the bus or with Hyprland. Where it
// cannot follow Hyprland, it answers what waits and ends.
package main

import (
	"fmt"
	"os"

	"mgem/helpers/internal/dbus"
	"mgem/helpers/internal/portal"
)

const (
	busName       = "org.freedesktop.impl.portal.desktop.mgem.background"
	interfaceName = "org.freedesktop.impl.portal.Background"
	// thisInstance is the answer to a program without a window: it may go on, and nothing is kept
	// about it, so nobody is ever asked to end it.
	thisInstance = uint32(2)
)

func main() {
	if err := run(); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}

func run() error {
	part := &portal.Part{Name: busName, Methods: map[string]portal.Method{
		"GetAppState":      {Interface: interfaceName},
		"NotifyBackground": {Interface: interfaceName, Takes: "oss"},
	}}
	part.Take = func(calls []*dbus.Message) {
		for _, reply := range answer(windows, calls...) {
			part.Send(reply)
		}
	}
	part.Heard = func(event, _ string) {
		if event != "openwindow" && event != "closewindow" {
			return
		}
		part.Send(&dbus.Message{Type: dbus.Signal, Path: portal.Path, Interface: interfaceName,
			Member: "RunningApplicationsChanged"})
	}
	return part.Run()
}

// answer returns what is to be sent back for each of the calls, nil where its caller waits for
// nothing. Calls that ask for the windows, which the function returns, share one look at them.
func answer(windows func() ([]window, error), calls ...*dbus.Message) []*dbus.Message {
	var apps dbus.Dict
	var err error
	looked := false
	replies := make([]*dbus.Message, len(calls))
	for i, m := range calls {
		if m.Member == "NotifyBackground" {
			replies[i] = m.Reply(uint32(0), dbus.Dict{"result": thisInstance})
			continue
		}
		if !looked {
			apps, err = running(windows)
			looked = true
		}
		if err != nil {
			// An empty answer would say that no program has a window.
			replies[i] = m.Refuse("org.freedesktop.DBus.Error.Failed", err.Error())
		} else {
			replies[i] = m.Reply(apps)
		}
	}
	return replies
}

// running returns the programs that have a window, each with 1 as the portal wants it, or an
// error where there is a window whose program cannot be told.
func running(windows func() ([]window, error)) (dbus.Dict, error) {
	open, err := windows()
	if err != nil {
		return nil, err
	}
	apps := dbus.Dict{}
	for _, w := range open {
		id, err := program(w)
		if err != nil {
			return nil, fmt.Errorf("the program of a window of the class %q: %w", w.Class, err)
		}
		if id != "" {
			apps[id] = uint32(1)
		}
	}
	return apps, nil
}
