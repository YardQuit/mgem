// SPDX-License-Identifier: GPL-3.0-or-later

// Package portal is what MGEM's parts of the desktop portal have in common: each is a program that
// D-Bus starts when the portal asks, answers its calls, and ends with the bus or with Hyprland.
package portal

import (
	"errors"
	"fmt"
	"os"

	"mgem/helpers/internal/dbus"
)

// Path is the object that every part has.
const Path = dbus.ObjectPath("/org/freedesktop/portal/desktop")

// MaxWaiting is how many calls may wait while others are looked at. More are refused.
const MaxWaiting = 16

// Method is one that can be called on the object at Path.
type Method struct {
	Interface string
	// Takes is the signature of its arguments.
	Takes string
}

// Part is one of MGEM's parts of the desktop portal.
type Part struct {
	// Name is what the bus knows it by.
	Name string
	// Methods has those that can be called, by their names. Every other call is refused.
	Methods map[string]Method
	// Take is given the calls that wait, all at once, and not again before it has returned. Each
	// is answered with Send, then or later.
	Take func(calls []*dbus.Message)
	// Changed is called when a window has opened or closed. It may be nil.
	Changed func()

	bus *dbus.Conn
}

// Run answers calls until the bus or Hyprland is gone, or another program has the name. Where it
// cannot follow Hyprland, it takes what waits and returns: nothing would end the program when its
// Hyprland is gone, and it would go on with that one in the next session.
func (p *Part) Run() error {
	bus, err := dbus.Session()
	if err != nil {
		return err
	}
	defer bus.Close()
	p.bus = bus
	name, err := bus.Call(&dbus.Message{Destination: dbus.Bus, Path: "/org/freedesktop/DBus", Interface: dbus.Bus,
		Member: "RequestName", Body: []any{p.Name, uint32(4)}}) // 4: not to wait in line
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
	events, err := hyprlandEvents()
	following := err == nil
	if following {
		go func() {
			follow(events, p.Changed)
			// The next call starts it again, with the environment of the session there is then.
			end(nil)
		}()
	} else {
		fmt.Fprintln(os.Stderr, "no word of windows:", err)
	}
	asked := make(chan *dbus.Message, MaxWaiting)
	go func() { end(p.read(name, asked)) }()
	go func() {
		for first := range asked {
			calls := []*dbus.Message{first}
			for len(asked) > 0 {
				calls = append(calls, <-asked)
			}
			p.take(calls)
			if !following {
				end(nil)
				return
			}
		}
	}()
	return <-ended
}

// Send sends the answer to a call, or a signal. It does nothing with nil, which is the answer to a
// caller that waits for none.
func (p *Part) Send(m *dbus.Message) {
	if m != nil {
		// That the bus is gone is seen by the reader.
		p.bus.Send(m)
	}
}

// read hands on the calls until the bus is gone. name is the number of the call that asked for the name.
func (p *Part) read(name uint32, asked chan<- *dbus.Message) error {
	for {
		m, err := p.bus.Read()
		switch {
		case err != nil:
			return fmt.Errorf("the session bus: %w", err)
		case m.Answers == name && (m.Signature != "u" || m.Body[0] != uint32(1)):
			return errors.New("the name " + p.Name + " is not to be had")
		case m.Type == dbus.MethodCall:
			select {
			case asked <- m:
			default:
				p.Send(m.Refuse("org.freedesktop.DBus.Error.LimitsExceeded", "Too many calls wait"))
			}
		}
	}
}

// take has those calls taken that are good, and refuses the others.
func (p *Part) take(calls []*dbus.Message) {
	var good []*dbus.Message
	for _, m := range calls {
		if refusal, text := p.wrong(m); refusal != "" {
			p.Send(m.Refuse("org.freedesktop.DBus.Error."+refusal, text))
		} else {
			good = append(good, m)
		}
	}
	if len(good) > 0 {
		p.Take(good)
	}
}

// wrong returns the error and the words by which a call is refused, or nothing for one that is good.
func (p *Part) wrong(m *dbus.Message) (refusal, text string) {
	method, known := p.Methods[m.Member]
	switch {
	case !known, m.Path != Path, m.Interface != method.Interface && m.Interface != "":
		return "UnknownMethod", "Unknown method"
	case m.Signature != method.Takes:
		return "InvalidArgs", "Wrong arguments"
	}
	return "", ""
}
