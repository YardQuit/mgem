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
	"errors"
	"fmt"
	"os"

	"mgem/helpers/internal/dbus"
)

const (
	busName       = "org.freedesktop.impl.portal.desktop.mgem.background"
	portalPath    = dbus.ObjectPath("/org/freedesktop/portal/desktop")
	interfaceName = "org.freedesktop.impl.portal.Background"
	// thisInstance is the answer to a program without a window: it may go on, and nothing is kept
	// about it, so nobody is ever asked to end it.
	thisInstance = uint32(2)
	// maxWaiting is how many calls may wait while Hyprland is asked. More are refused.
	maxWaiting = 16
)

// signatures has the methods and what each takes.
var signatures = map[string]string{"GetAppState": "", "NotifyBackground": "oss"}

func main() {
	if err := run(); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}

func run() error {
	bus, err := dbus.Session()
	if err != nil {
		return err
	}
	defer bus.Close()
	name, err := bus.Call(&dbus.Message{Destination: dbus.Bus, Path: "/org/freedesktop/DBus", Interface: dbus.Bus,
		Member: "RequestName", Body: []any{busName, uint32(4)}}) // 4: not to wait in line
	if err != nil {
		return err
	}
	ended := make(chan error, 1)
	end := func(err error) {
		select {
		case ended <- err:
		default: // It ends already.
		}
	}
	send := func(reply *dbus.Message) {
		if reply != nil {
			// That the bus is gone is seen by the reader.
			bus.Send(reply)
		}
	}
	events, err := hyprlandEvents()
	following := err == nil
	if following {
		go func() {
			follow(events, func() {
				send(&dbus.Message{Type: dbus.Signal, Path: portalPath, Interface: interfaceName,
					Member: "RunningApplicationsChanged"})
			})
			// The next call starts it again, with the environment of the session there is then.
			end(nil)
		}()
	} else {
		fmt.Fprintln(os.Stderr, "no word of windows:", err)
	}
	asked := make(chan *dbus.Message, maxWaiting)
	go func() {
		for {
			m, err := bus.Read()
			switch {
			case err != nil:
				end(fmt.Errorf("the session bus: %w", err))
				return
			case m.Answers == name && (m.Signature != "u" || m.Body[0] != uint32(1)):
				end(errors.New("the name " + busName + " is not to be had"))
				return
			case m.Type == dbus.MethodCall:
				select {
				case asked <- m:
				default:
					send(m.Refuse("org.freedesktop.DBus.Error.LimitsExceeded", "Too many calls wait"))
				}
			}
		}
	}()
	go func() {
		p := &portal{windows: windows}
		for first := range asked {
			calls := []*dbus.Message{first}
			for len(asked) > 0 {
				calls = append(calls, <-asked)
			}
			for _, reply := range p.answer(calls...) {
				send(reply)
			}
			// Without events nothing would end the program when its Hyprland is gone, and it would
			// go on asking that one in the next session.
			if !following {
				end(nil)
				return
			}
		}
	}()
	return <-ended
}

// portal answers the calls of the desktop portal.
type portal struct {
	// windows returns the windows that are open.
	windows func() ([]window, error)
}

// answer returns what is to be sent back for each of the calls, nil where its caller waits for
// nothing. Calls that ask for the windows share one look at them.
func (p *portal) answer(calls ...*dbus.Message) []*dbus.Message {
	var apps dbus.Dict
	var err error
	looked := false
	replies := make([]*dbus.Message, len(calls))
	for i, m := range calls {
		signature, known := signatures[m.Member]
		switch {
		case !known, m.Path != portalPath, m.Interface != interfaceName && m.Interface != "":
			replies[i] = m.Refuse("org.freedesktop.DBus.Error.UnknownMethod", "Unknown method")
		case m.Signature != signature:
			replies[i] = m.Refuse("org.freedesktop.DBus.Error.InvalidArgs", "Wrong arguments")
		case m.Member == "NotifyBackground":
			replies[i] = m.Reply(uint32(0), dbus.Dict{"result": thisInstance})
		default:
			if !looked {
				apps, err = p.running()
				looked = true
			}
			if err != nil {
				// An empty answer would say that no program has a window.
				replies[i] = m.Refuse("org.freedesktop.DBus.Error.Failed", err.Error())
			} else {
				replies[i] = m.Reply(apps)
			}
		}
	}
	return replies
}

// running returns the programs that have a window, each with 1 as the portal wants it, or an
// error where there is a window whose program cannot be told.
func (p *portal) running() (dbus.Dict, error) {
	open, err := p.windows()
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
