// SPDX-License-Identifier: GPL-3.0-or-later

// Package portal is what MGEM's parts of the desktop portal have in common: each is a program that
// D-Bus starts when the portal asks, answers its calls, and ends with the bus or with Hyprland.
package portal

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"os/signal"
	"sync"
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

// SessionInterface is that of a session, an object of its own too, which goes on until it is closed.
const SessionInterface = "org.freedesktop.impl.portal.Session"

// properties is the interface by which the properties of an object are read.
const properties = "org.freedesktop.DBus.Properties"

// Close is the method by which the portal ends a request, which is the one at the Path of the call.
var Close = Method{Interface: requestInterface, Guarded: true, Elsewhere: true}

// CloseSession is the one by which it ends a session.
var CloseSession = Method{Interface: SessionInterface, Guarded: true, Elsewhere: true}

// Method is one that can be called on the object at Path.
type Method struct {
	Interface string
	// Takes is the signature of its arguments.
	Takes string
	// Guarded is whether only the portal itself may call it, for a Part with Gone. The portal lets
	// others take over its name, so this does not hold against a program that goes that far.
	Guarded bool
	// Elsewhere is whether it is called on other objects than the one at Path.
	Elsewhere bool
}

// Part is one of MGEM's parts of the desktop portal.
type Part struct {
	// Name is what the bus knows it by.
	Name string
	// Methods has those that can be called, by their names. Two of the same name have their interface and a dot
	// before it. Every other call is refused.
	Methods map[string]Method
	// Facts has the properties of an interface at Path. They are read without Take.
	Facts Facts
	// Take is given the calls that wait, all at once, and not again before it has returned. Each
	// is answered with Send, then or later.
	Take func(calls []*dbus.Message)
	// Heard is called with what Hyprland tells of: the name of each event and what it is about. It may be nil.
	Heard func(event, about string)
	// Begun is called once when the name is this program's, before the first Take. It may be nil.
	Begun func()
	// Gone is called when the portal that made the calls so far has gone, and waits for no answer.
	// It may be nil.
	Gone func()
	// Other is the name of a part that this one asks, and Lost is called, in line with the calls, when that has
	// ended. It may be empty.
	Other string
	Lost  func()

	bus *dbus.Conn
	// answers has, by the numbers of the calls of Ask, who waits for what comes back.
	answers map[uint32]chan<- *dbus.Message
	asking  sync.Mutex
	// owner is who has the portal's name, by its unique one, or empty.
	owner string
}

// Facts are the properties of an Interface.
type Facts struct {
	Interface string
	Values    dbus.Dict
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
	p.bus, p.answers = bus, map[uint32]chan<- *dbus.Message{}
	if p.Gone != nil {
		if p.owner, err = p.follow(frontend); err != nil {
			return err
		}
	}
	if p.Other != "" {
		if _, err := p.follow(p.Other); err != nil {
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
			follow(events, p.Heard)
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

// Ask calls another program, by the unique name that Owner has returned, and waits for its answer, which it returns
// together with the error that the answer says, if it is one. Take must not wait for it, as calls are held up then.
func (p *Part) Ask(ctx context.Context, m *dbus.Message) (*dbus.Message, error) {
	if ctx.Err() != nil {
		return nil, context.Cause(ctx)
	}
	came := make(chan *dbus.Message, 1)
	p.asking.Lock()
	number, err := p.bus.Call(m)
	if err == nil {
		p.answers[number] = came
	}
	p.asking.Unlock()
	if err != nil {
		return nil, err
	}
	select {
	case reply := <-came:
		return reply, reply.Err()
	case <-ctx.Done():
		p.asking.Lock()
		delete(p.answers, number)
		p.asking.Unlock()
		return nil, fmt.Errorf("%s has not answered: %w", m.Member, context.Cause(ctx))
	}
}

// AskBus calls a method of the bus itself as Ask does.
func (p *Part) AskBus(ctx context.Context, member string, arguments ...any) (*dbus.Message, error) {
	return p.Ask(ctx, toBus(member, arguments...))
}

// Owner returns the unique name of the program that has a name, after starting it where it does not run.
func (p *Part) Owner(ctx context.Context, name string) (string, error) {
	// Where the bus cannot start it, it may be running all the same.
	if reply, err := p.AskBus(ctx, "StartServiceByName", name, uint32(0)); reply == nil {
		return "", err
	}
	reply, err := p.AskBus(ctx, "GetNameOwner", name)
	if err != nil {
		return "", err
	}
	owner, _ := reply.Body[0].(string)
	return owner, nil
}

// Settled waits until the portal has dealt with all signals that it was sent before.
func (p *Part) Settled(ctx context.Context) error {
	reply, err := p.AskBus(ctx, "GetNameOwner", frontend)
	if reply == nil {
		return err
	}
	owner, running := reply.Body[0].(string)
	if err != nil || !running {
		return nil
	}
	// It takes signals and questions for a property in the order that they come. The answer itself does not matter.
	if reply, err = p.Ask(ctx, &dbus.Message{Destination: owner, Path: Path, Interface: properties, Member: "Get",
		Body: []any{"org.freedesktop.portal.ScreenCast", "version"}}); reply == nil {
		return err
	}
	return nil
}

func toBus(member string, arguments ...any) *dbus.Message {
	return &dbus.Message{Destination: dbus.Bus, Path: "/org/freedesktop/DBus", Interface: dbus.Bus, Member: member,
		Body: arguments}
}

// follow returns who has a name, or nothing when nobody has, and has the bus tell when that changes. It comes before
// any call is read.
func (p *Part) follow(name string) (string, error) {
	changes := fmt.Sprintf("type='signal',sender='%s',member='%s',arg0='%s'", dbus.Bus, ownerChanged, name)
	if _, err := p.bus.Request(toBus("AddMatch", changes)); err != nil {
		return "", err
	}
	reply, err := p.bus.Request(toBus("GetNameOwner", name))
	if reply != nil && reply.Type == dbus.Error {
		// It has none: the portal starts its parts before it takes its name.
		return "", nil
	}
	if err != nil {
		return "", err
	}
	owner, _ := reply.Body[0].(string)
	return owner, nil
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
		case m.Answers == name:
			if p.Begun != nil {
				p.Begun()
			}
		case m.Answers != 0:
			p.asking.Lock()
			came := p.answers[m.Answers]
			delete(p.answers, m.Answers)
			p.asking.Unlock()
			if came != nil {
				came <- m
			}
		case m.Type == dbus.Signal:
			// The bus says this before it passes on anything from the new owner.
			if m.Sender != dbus.Bus || m.Member != ownerChanged || m.Signature != "sss" {
				continue
			}
			if m.Body[0] == frontend && p.Gone != nil {
				p.owner = m.Body[2].(string)
				// In line with the calls, as one of the old owner can wait still.
				waiting <- asked{m, true}
			} else if m.Body[0] == p.Other && m.Body[1] != "" {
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
			if m.Body[0] == frontend {
				p.Gone()
			} else {
				p.Lost()
			}
		} else if refusal, text := p.wrong(m); refusal != "" {
			p.Send(m.Refuse("org.freedesktop.DBus.Error."+refusal, text))
		} else if m.Interface == properties {
			p.Send(p.Facts.answer(m.Message))
		} else {
			good = append(good, m.Message)
		}
	}
	takeGood()
}

// wrong returns the error and the words by which a call is refused, or nothing for one that is good.
func (p *Part) wrong(m asked) (refusal, text string) {
	method, known := p.Methods[m.Interface+"."+m.Member]
	if !known {
		method, known = p.Methods[m.Member]
	}
	if takes, reads := map[string]string{"Get": "ss", "GetAll": "s"}[m.Member]; reads && m.Interface == properties {
		method, known = Method{Interface: properties, Takes: takes, Elsewhere: true}, true
	}
	switch {
	case !known, m.Path != Path && !method.Elsewhere,
		m.Interface != method.Interface && m.Interface != "":
		return "UnknownMethod", "Unknown method"
	case m.Signature != method.Takes:
		return "InvalidArgs", "Wrong arguments"
	case method.Guarded && !m.trusted:
		return "AccessDenied", "Only the desktop portal may ask for this"
	}
	return "", ""
}

// answer returns the answer to a call for one or all of the properties. Other objects than the one at Path have none.
func (f Facts) answer(m *dbus.Message) *dbus.Message {
	mine := m.Path == Path && m.Body[0] == f.Interface
	if m.Member == "GetAll" {
		if !mine {
			return m.Reply(dbus.Dict{})
		}
		return m.Reply(f.Values)
	}
	if value, known := f.Values[m.Body[1].(string)].(uint32); mine && known {
		return m.Reply(Argument("v", []any{"u", Number(value)}))
	}
	return m.Refuse("org.freedesktop.DBus.Error.UnknownProperty", "Unknown property")
}

// Argument returns a value of a type that Go has no one type for, as dbus.Arguments takes it. It is for types that are
// written in the program.
func Argument(kind string, value any) any {
	body, err := dbus.Arguments(kind, []any{value})
	if err != nil {
		panic(err)
	}
	return body[0]
}

// Number returns a number as Argument takes it.
func Number[N ~int | ~int32 | ~uint32 | ~uint64](value N) json.Number {
	return json.Number(fmt.Sprint(value))
}
