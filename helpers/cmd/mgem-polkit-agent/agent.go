// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"encoding/json"
	"fmt"
	"io"
	"os"
	"slices"
	"strings"
	"sync/atomic"
	"time"
	"unicode"
	"unicode/utf8"

	"mgem/helpers/internal/dbus"
	"mgem/helpers/internal/typed"
)

const (
	polkitName     = "org.freedesktop.PolicyKit1"
	agentPath      = dbus.ObjectPath("/org/mgem/PolicyKit1/AuthenticationAgent")
	agentInterface = polkitName + ".AuthenticationAgent"
)

const (
	// most is how many requests may wait. More are refused.
	most = 10
	// maxCookie is what polkit's helper takes of the name that polkit gives a request.
	maxCookie = 4096
	// maxText is how much is shown of a text from outside, in letters.
	maxText = 4000
	// maxMessage is how long what is to be done may be, in letters. It is shown in full or not asked.
	maxMessage = 20000
	// maxMarks is how many marks one letter may have there. No script needs more.
	maxMarks = 4
	// lookPause is how often it is looked whether the screen was locked while something is asked.
	lookPause = 200 * time.Millisecond
	// calmTime is for how long a finger may be on the reader for something else: the last request,
	// the lock screen, the light.
	calmTime = 2 * time.Second
	// How long after a refusal, at first and at most, it reports to polkit again.
	registerPause, longestPause = 2 * time.Second, time.Minute
)

// signatures has the methods of an agent and the arguments that each takes.
var signatures = map[string]string{"BeginAuthentication": "sssa{ss}sa(sa{sv})", "CancelAuthentication": "s"}

// agent has the requests of polkit and what is known of the reader and the screens. All that it
// does is done by one goroutine, serve; the others hand it what is to be done.
type agent struct {
	bus interface {
		Call(*dbus.Message) (uint32, error)
		Send(*dbus.Message) error
	}
	out io.Writer
	do  chan func()
	// waiting has what is to be done with the answers to its own calls.
	waiting map[uint32]func(*dbus.Message)
	// polkit is the name on the bus of the one who may ask, or empty. Whoever reads the bus looks at it too.
	polkit atomic.Value

	// The first request is shown, unless the screen is locked.
	requests []*request
	shown    *request
	count    int
	printed  string
	// held is the answer to the request that is shown, until a check takes it.
	held answer

	// fingers is whether PAM takes them, as far as is known, and dark whether the screens are off.
	fingers, dark      bool
	calm               time.Time
	wasLocked, looking bool
}

func newAgent(bus *dbus.Conn, out io.Writer, held []byte) *agent {
	a := &agent{bus: bus, out: out, do: make(chan func()), waiting: map[uint32]func(*dbus.Message){},
		held: answer{room: held}, fingers: true}
	a.polkit.Store("")
	return a
}

// serve does what the bus, the window and the time bring, until the input ends or the bus is gone.
// room is where the input is read.
func (a *agent) serve(read func() (*dbus.Message, error), in io.Reader, room []byte) error {
	lost, ended := make(chan error, 1), make(chan struct{})
	go func() {
		for {
			m, err := read()
			if err != nil {
				lost <- err
				return
			}
			a.do <- func() { a.arrived(m) }
		}
	}()
	go func() {
		defer close(ended)
		typed.Listen(in, room, func(line []byte) {
			done := make(chan struct{})
			a.do <- func() {
				a.heard(line)
				close(done)
			}
			<-done
		})
	}()
	go func() { a.do <- a.follow }()
	for {
		select {
		case one := <-a.do:
			one()
		case <-ended:
			a.refuseAll()
			return nil
		case err := <-lost:
			a.held.wipe()
			return fmt.Errorf("the system bus: %w", err)
		}
	}
}

// after has something done later. It does not make its caller wait.
func (a *agent) after(pause time.Duration, what func()) {
	time.AfterFunc(pause, func() { a.do <- what })
}

// call calls a method and does then with the answer, which can be an error.
func (a *agent) call(m dbus.Message, then func(*dbus.Message)) {
	number, err := a.bus.Call(&m)
	if err != nil {
		then(&dbus.Message{Type: dbus.Error, ErrorName: err.Error()})
		return
	}
	a.waiting[number] = then
}

// find does then with the unique name of the program that has a name, after starting it where the
// bus knows how, or with an empty one.
func (a *agent) find(name string, then func(owner string)) {
	bus := dbus.Message{Destination: dbus.Bus, Path: "/org/freedesktop/DBus", Interface: dbus.Bus}
	start, ask := bus, bus
	start.Member, start.Body = "StartServiceByName", []any{name, uint32(0)}
	ask.Member, ask.Body = "GetNameOwner", []any{name}
	// Where the bus cannot start it, it may be running all the same.
	a.call(start, func(*dbus.Message) {
		a.call(ask, func(m *dbus.Message) {
			owner, _ := result[string](m)
			then(owner)
		})
	})
}

// result returns what a call was answered with, if that is one thing of the type T.
func result[T any](m *dbus.Message) (T, bool) {
	var none T
	if m.Type != dbus.MethodReturn || len(m.Body) != 1 {
		return none, false
	}
	found, ok := m.Body[0].(T)
	return found, ok
}

// follow has the bus tell who is polkit, now and later.
func (a *agent) follow() {
	rule := "type='signal',sender='" + dbus.Bus + "',member='NameOwnerChanged',arg0='" + polkitName + "'"
	a.call(dbus.Message{Destination: dbus.Bus, Path: "/org/freedesktop/DBus", Interface: dbus.Bus, Member: "AddMatch",
		Body: []any{rule}}, func(*dbus.Message) { a.find(polkitName, a.appeared) })
}

// appeared takes the name of the one who is polkit from now on, or an empty one.
func (a *agent) appeared(owner string) {
	if owner == a.polkit.Load() {
		return
	}
	a.refuseAll()
	a.polkit.Store(owner)
	if owner != "" {
		a.register(owner, registerPause)
	}
}

// register reports to polkit, again and again while another agent is there.
func (a *agent) register(polkit string, pause time.Duration) {
	a.findSession(func(id string) {
		a.call(dbus.Message{
			Destination: polkit, Path: "/org/freedesktop/PolicyKit1/Authority", Interface: polkitName + ".Authority",
			Member: "RegisterAuthenticationAgent",
			Body: []any{
				dbus.Detailed{Kind: "unix-session", Details: dbus.Dict{"session-id": id}}, language(), string(agentPath),
			},
		}, func(m *dbus.Message) {
			err := m.Err()
			if err == nil {
				return
			}
			fmt.Fprintln(os.Stderr, "polkit does not take this agent:", err)
			a.after(pause, func() {
				if a.polkit.Load() == polkit {
					a.register(polkit, min(longestPause, pause*2))
				}
			})
		})
	})
}

// findSession does then with the number of the login that this runs in. logind says which, also
// for what systemd has started beside it. polkit compares it with what it finds out itself.
func (a *agent) findSession(then func(id string)) {
	a.find("org.freedesktop.login1", func(logind string) {
		a.call(dbus.Message{
			Destination: logind, Path: "/org/freedesktop/login1/session/auto", Interface: "org.freedesktop.DBus.Properties",
			Member: "Get", Body: []any{"org.freedesktop.login1.Session", "Id"},
		}, func(m *dbus.Message) {
			id, ok := result[string](m)
			if !ok {
				id = os.Getenv("XDG_SESSION_ID")
			}
			then(id)
		})
	})
}

// language returns the one of the session, in which polkit is to say what is asked.
func language() string {
	for _, name := range []string{"LC_ALL", "LC_MESSAGES", "LANG"} {
		if value := os.Getenv(name); value != "" {
			return value
		}
	}
	return "C"
}

// wants reports whether the arguments of a message are to be read at all. Whoever reads the bus asks.
func (a *agent) wants(m *dbus.Message) bool {
	if m.Type == dbus.Signal {
		return m.Sender == dbus.Bus && m.Member == "NameOwnerChanged"
	}
	return m.Path == agentPath && m.Interface == agentInterface && a.isPolkit(m.Sender) &&
		m.Signature != "" && m.Signature == signatures[m.Member]
}

// isPolkit reports whether the one with this unique name may ask. While there is no polkit nobody may.
func (a *agent) isPolkit(sender string) bool { return sender != "" && sender == a.polkit.Load() }

// arrived takes a message from the bus.
func (a *agent) arrived(m *dbus.Message) {
	switch {
	case m.Answers != 0:
		then := a.waiting[m.Answers]
		delete(a.waiting, m.Answers)
		then(m)
	case m.Type == dbus.MethodCall:
		a.called(m)
	case m.Sender == dbus.Bus && m.Member == "NameOwnerChanged" && m.Signature == "sss" && m.Body != nil && m.Body[0] == polkitName:
		a.appeared(m.Body[2].(string))
	}
}

// send sends the answer to a call, if its caller waits for one. That the bus is gone is seen by
// whoever reads it.
func (a *agent) send(m *dbus.Message) {
	if m != nil {
		a.bus.Send(m)
	}
}

// called does what polkit asks for.
func (a *agent) called(m *dbus.Message) {
	signature, known := signatures[m.Member]
	switch {
	case m.Path != agentPath || m.Interface != agentInterface || !known:
		a.send(m.Refuse("org.freedesktop.DBus.Error.UnknownMethod", "Unknown method"))
	case !a.isPolkit(m.Sender):
		a.send(m.Refuse("org.freedesktop.DBus.Error.AccessDenied", "Only polkit may ask"))
	// Its arguments were not read when it was not polkit yet as it came.
	case m.Signature != signature || m.Body == nil:
		a.send(m.Refuse("org.freedesktop.DBus.Error.InvalidArgs", "Wrong arguments"))
	case m.Member == "CancelAuthentication":
		for _, one := range slices.Clone(a.requests) {
			if one.cookie == m.Body[0] {
				a.end(one, false)
			}
		}
		a.send(m.Reply())
	default:
		a.begin(m)
	}
}

// begin takes a request, which is the call for it.
func (a *agent) begin(m *dbus.Message) {
	cookie := m.Body[4].(string)
	var people []uint32
	for _, one := range m.Body[5].([]dbus.Detailed) {
		if uid, ok := one.Details["uid"].(uint32); ok && one.Kind == "unix-user" {
			people = append(people, uid)
		}
	}
	if len(people) == 0 || len(a.requests) >= most || len(cookie) > maxCookie || strings.Contains(cookie, "\n") {
		a.send(m.Refuse(polkitName+".Error.Failed", "Nobody can be asked"))
		return
	}
	message := m.Body[1].(string)
	if utf8.RuneCountInString(message) > maxMessage {
		fmt.Fprintln(os.Stderr, "What a program wants to have allowed is too long to be read, and is refused")
		a.send(m.Refuse(polkitName+".Error.Failed", "The message is too long to be shown"))
		return
	}
	a.count++
	a.requests = append(a.requests, &request{
		agent: a, call: m, id: a.count, cookie: cookie,
		action: shortened(m.Body[0].(string)), message: unpiled(message),
		people: accountsOf(people), person: max(0, slices.Index(people, uint32(os.Getuid()))),
	})
	if !a.looking {
		a.looking = true
		a.after(lookPause, a.look)
	}
	a.show()
}

// unpiled returns a text with no more than maxMarks marks at a letter, and a sign where there were more. They pile up,
// and would be drawn over the lines above.
func unpiled(text string) string {
	marks := 0
	return strings.Map(func(r rune) rune {
		if !unicode.In(r, unicode.M, unicode.Cf) {
			marks = 0
			return r
		}
		switch marks++; {
		case marks <= maxMarks:
			return r
		case marks == maxMarks+1:
			return '\uFFFD'
		}
		return -1
	}, text)
}

// shortened returns what is shown of a text from outside.
func shortened(text string) string {
	count := 0
	for at := range text {
		if count++; count > maxText {
			return text[:at] + "…"
		}
	}
	return text
}

// show brings the next request forward when there is room, and prints what has changed.
func (a *agent) show() {
	if a.shown == nil && len(a.requests) > 0 {
		locked := isLocked()
		if a.wasLocked && !locked {
			a.calmDown()
		}
		a.wasLocked = locked
		if !locked {
			next := a.requests[0]
			a.shown = next
			// A finger that is on the reader as the question comes up is no answer to it.
			a.after(500*time.Millisecond, func() { a.seekFor(next) })
		}
	}
	state := []byte(`{"id": 0}`)
	if a.shown != nil {
		// Texts, numbers and truths always have a form in JSON.
		state, _ = json.Marshal(a.shown.state())
	}
	if string(state) != a.printed {
		a.printed = string(state)
		a.out.Write(append(state, '\n'))
	}
}

func (a *agent) calmDown() { a.calm = time.Now().Add(calmTime) }

// seekFor has a request look for a finger, once it is calm, if it is still the one that is shown.
func (a *agent) seekFor(one *request) {
	if left := time.Until(a.calm); left > 0 {
		a.after(left, func() { a.seekFor(one) })
	} else if one == a.shown {
		one.seek(seekTries)
	}
}

// end tells polkit what came of a request. After a refusal polkit takes no finger for it either.
func (a *agent) end(one *request, allowed bool) {
	at := slices.Index(a.requests, one)
	if at < 0 {
		return
	}
	a.requests = slices.Delete(a.requests, at, at+1)
	one.drop()
	if one == a.shown {
		a.shown = nil
	}
	if allowed {
		a.calmDown()
		a.send(one.call.Reply())
	} else {
		a.send(one.call.Refuse(polkitName+".Error.Cancelled", "Refused"))
	}
	a.show()
}

func (a *agent) refuseAll() {
	for _, one := range slices.Clone(a.requests) {
		a.end(one, false)
	}
}

// look refuses what is shown when the screen gets locked: a finger that is to open the lock screen
// must not allow what is hidden behind it.
func (a *agent) look() {
	if a.shown != nil && isLocked() {
		a.end(a.shown, false)
	}
	a.show()
	if a.looking = len(a.requests) > 0; a.looking {
		a.after(lookPause, a.look)
	}
}

// darken is told whether the screens are off. The touch that is to light them must not allow what
// nobody sees.
func (a *agent) darken(now bool) {
	lit := a.dark && !now
	a.dark = now
	if a.dark && a.shown != nil && !a.shown.checking() {
		a.shown.drop()
	} else if lit {
		a.calmDown()
		if a.shown != nil {
			a.seekFor(a.shown)
		}
	}
}

// heard takes a line from the window.
func (a *agent) heard(line []byte) {
	if said, ok := typed.Fields(line); !ok || !a.told(said) {
		// Without the line, which could have a password in it.
		fmt.Fprintln(os.Stderr, "A line was not understood")
	}
	a.show()
}

// told does what the window says, and reports whether that made sense.
func (a *agent) told(said map[string]any) bool {
	if dark, given := said["dark"]; given {
		now, ok := dark.(bool)
		if ok {
			a.darken(now)
		}
		return ok
	}
	id, ok := said["id"].(int)
	if !ok || a.shown == nil || id != a.shown.id {
		return ok
	}
	if text, given := said["answer"]; given {
		typed, isText := text.([]byte)
		question, isAsked := said["question"].([]byte)
		if isText && isAsked {
			a.shown.answer(typed, string(question))
		}
		return isText && isAsked
	}
	if person, given := said["person"]; given {
		number, ok := person.(int)
		if ok {
			a.shown.choose(number)
		}
		return ok
	}
	if _, given := said["refuse"]; given {
		a.end(a.shown, false)
	}
	return true
}
