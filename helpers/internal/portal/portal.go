// SPDX-License-Identifier: GPL-3.0-or-later

// Package portal is what MGEM's parts of the desktop portal have in common: each is a program that
// D-Bus starts when the portal asks, answers its calls, and ends with the bus or with Hyprland.
package portal

import (
	"errors"
	"fmt"
	"os"
	"os/signal"
	"syscall"

	"mgem/helpers/internal/dbus"
)

// Path is the object that every part has.
const Path = dbus.ObjectPath("/org/freedesktop/portal/desktop")

// frontend is the name of the portal itself, which all programs ask.
const frontend = "org.freedesktop.portal.Desktop"

// ownerChanged is the signal of the bus that a name belongs to another program now, or to none.
const ownerChanged = "NameOwnerChanged"

// MaxWaiting is how many calls may wait while others are looked at. More are refused.
const MaxWaiting = 16

// requestInterface is that of a request, an object of its own whose path the portal gives with the
// call that begins it.
const requestInterface = "org.freedesktop.impl.portal.Request"

// Close is the method by which the portal ends a request, which is the one at the Path of the call.
var Close = Method{Interface: requestInterface, Guarded: true}

// Method is one that can be called on the object at Path.
type Method struct {
	Interface string
	// Takes is the signature of its arguments.
	Takes string
	// Guarded is whether only the portal itself may call it, for a Part with Gone. The portal lets
	// others take over its name, so this does not hold against a program that goes that far.
	Guarded bool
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
	// Gone is called when the portal that made the calls so far has gone, and waits for no answer.
	// It may be nil.
	Gone func()

	bus *dbus.Conn
	// owner is who has the portal's name, by its unique one, or empty.
	owner string
}

// asked is a call that waits, or the signal that the portal has gone.
type asked struct {
	*dbus.Message
	// trusted is whether the portal itself has sent it.
	trusted bool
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
	if p.Gone != nil {
		if err := p.findFrontend(); err != nil {
			return err
		}
	}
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
	waiting := make(chan asked, MaxWaiting)
	go func() { end(p.read(name, waiting)) }()
	go func() {
		for first := range waiting {
			calls := []asked{first}
			for len(waiting) > 0 {
				calls = append(calls, <-waiting)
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

// RunUntilTold does the same, and returns also when this program is told to end, so that its caller can clear up.
func (p *Part) RunUntilTold() error {
	told := make(chan os.Signal, 1)
	signal.Notify(told, syscall.SIGTERM, syscall.SIGINT, syscall.SIGHUP)
	ended := make(chan error, 1)
	go func() { ended <- p.Run() }()
	select {
	case err := <-ended:
		return err
	case <-told:
		return nil
	}
}

// Send sends the answer to a call, or a signal. It does nothing with nil, which is the answer to a
// caller that waits for none.
func (p *Part) Send(m *dbus.Message) {
	if m != nil {
		// That the bus is gone is seen by the reader.
		p.bus.Send(m)
	}
}

// findFrontend notes who the portal is, and has the bus tell when that changes. It comes before any call is read.
func (p *Part) findFrontend() error {
	ask := func(member, argument string) (*dbus.Message, error) {
		return p.bus.Request(&dbus.Message{Destination: dbus.Bus, Path: "/org/freedesktop/DBus",
			Interface: dbus.Bus, Member: member, Body: []any{argument}})
	}
	changes := fmt.Sprintf("type='signal',sender='%s',member='%s',arg0='%s'", dbus.Bus, ownerChanged, frontend)
	if _, err := ask("AddMatch", changes); err != nil {
		return err
	}
	reply, err := ask("GetNameOwner", frontend)
	if reply != nil && reply.Type == dbus.Error {
		// It has none: the portal starts its parts before it takes its name.
		return nil
	}
	if err != nil {
		return err
	}
	p.owner, _ = reply.Body[0].(string)
	return nil
}

// read hands on the calls until the bus is gone. name is the number of the call that asked for the name.
func (p *Part) read(name uint32, waiting chan<- asked) error {
	for {
		m, err := p.bus.Read()
		switch {
		case err != nil:
			return fmt.Errorf("the session bus: %w", err)
		case m.Answers == name && (m.Signature != "u" || m.Body[0] != uint32(1)):
			return errors.New("the name " + p.Name + " is not to be had")
		case m.Type == dbus.Signal:
			// The bus says this before it passes on anything from the new owner.
			if m.Sender == dbus.Bus && m.Member == ownerChanged && m.Signature == "sss" && m.Body[0] == frontend {
				p.owner = m.Body[2].(string)
				// In line with the calls, as one of the old owner can wait still.
				waiting <- asked{m, true}
			}
		case m.Type == dbus.MethodCall:
			select {
			case waiting <- asked{m, m.Sender == p.owner}:
			default:
				p.Send(m.Refuse("org.freedesktop.DBus.Error.LimitsExceeded", "Too many calls wait"))
			}
		}
	}
}

// take has those calls taken that are good, and refuses the others.
func (p *Part) take(calls []asked) {
	var good []*dbus.Message
	takeGood := func() {
		if len(good) > 0 {
			p.Take(good)
			good = nil
		}
	}
	for _, m := range calls {
		if m.Type == dbus.Signal {
			takeGood()
			p.Gone()
		} else if refusal, text := p.wrong(m); refusal != "" {
			p.Send(m.Refuse("org.freedesktop.DBus.Error."+refusal, text))
		} else {
			good = append(good, m.Message)
		}
	}
	takeGood()
}

// wrong returns the error and the words by which a call is refused, or nothing for one that is good.
func (p *Part) wrong(m asked) (refusal, text string) {
	method, known := p.Methods[m.Member]
	switch {
	case !known, m.Path != Path && method.Interface != requestInterface,
		m.Interface != method.Interface && m.Interface != "":
		return "UnknownMethod", "Unknown method"
	case m.Signature != method.Takes:
		return "InvalidArgs", "Wrong arguments"
	case method.Guarded && !m.trusted:
		return "AccessDenied", "Only the desktop portal may ask for this"
	}
	return "", ""
}
