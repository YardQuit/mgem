// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"encoding/json"
	"fmt"
	"io"
	"os"
	"time"

	"mgem/helpers/internal/dbus"
)

const (
	serviceName = "org.freedesktop.Notifications"
	servicePath = dbus.ObjectPath("/org/freedesktop/Notifications")
	busPath     = dbus.ObjectPath("/org/freedesktop/DBus")
)

// Why a notice is closed, as the program is told.
const (
	expired uint32 = iota + 1
	dismissed
	withdrawn
)

// How many of the unread ones the shell is told of, how many critical ones come back on the
// screen after a new start, and how many calls wait until it is known who made them: of all
// programs and of one.
const (
	maxLatest, maxBack  = 5, 4
	maxHeld, maxHeldOne = 16, 4
)

// introspection is what a program is told that asks what can be called here.
const introspection = `<node><interface name="org.freedesktop.Notifications">
<method name="Notify">
<arg type="s" direction="in"/><arg type="u" direction="in"/><arg type="s" direction="in"/>
<arg type="s" direction="in"/><arg type="s" direction="in"/><arg type="as" direction="in"/>
<arg type="a{sv}" direction="in"/><arg type="i" direction="in"/><arg type="u" direction="out"/></method>
<method name="CloseNotification"><arg type="u" direction="in"/></method>
<method name="GetCapabilities"><arg type="as" direction="out"/></method>
<method name="GetServerInformation">
<arg type="s" direction="out"/><arg type="s" direction="out"/><arg type="s" direction="out"/>
<arg type="s" direction="out"/></method>
<signal name="NotificationClosed"><arg type="u"/><arg type="u"/></signal>
<signal name="ActionInvoked"><arg type="u"/><arg type="s"/></signal>
</interface></node>`

// connection is what a keeper needs of a dbus.Conn.
type connection interface {
	Call(*dbus.Message) (uint32, error)
	Send(*dbus.Message) error
}

// sender is a program on the bus that has called us. As long as it is not known who it is, its
// calls are held.
type sender struct {
	known bool
	identity
	held []*dbus.Message
}

// rules is what the person has chosen: whether only critical notices come on the screen, and for some
// programs "keep", when their notices never do, or "never", when they are not even kept.
type rules struct {
	Quiet    bool `json:"quiet"`
	Programs []struct {
		Name string `json:"name"`
		Show string `json:"show"`
	} `json:"programs"`
}

// of returns what is chosen for a program, or an empty text.
func (r *rules) of(program string) string {
	for _, one := range r.Programs {
		if one.Name == program {
			return one.Show
		}
	}
	return ""
}

// keeper is the notices and all that happens to them. One goroutine uses it. It keeps only while
// it has the name on the bus: another program that has it may use the same file.
type keeper struct {
	bus      connection
	busID    string
	out      io.Writer
	store    store
	pictures interface {
		want(*notice, drawing)
		tidy(map[string]bool, time.Time)
	}
	proc string
	now  func() time.Time

	serving bool
	// ruled is whether the shell has said what the person has chosen.
	ruled   bool
	rules   rules
	senders map[string]*sender
	held    int
	// answers has what is to be done with the answer to each call of ours.
	answers map[uint32]func(*dbus.Message)
	// each is for what a program sends and all for what everyone does, shown for what comes on
	// the screen.
	each, all, shown *meter
	drawn            int

	// untold is whether the shell does not know yet how things are, and unsaved whether the file
	// does not.
	untold, unsaved bool
}

func newKeeper(bus connection, busID string, out io.Writer, path string) *keeper {
	return &keeper{
		bus: bus, busID: busID, out: out, store: store{path: path}, proc: "/proc", now: time.Now,
		senders: map[string]*sender{}, answers: map[uint32]func(*dbus.Message){},
		each: newMeter(30, 5), all: newMeter(100, 20), shown: newMeter(6, 0.5),
	}
}

func (k *keeper) say(what any) {
	line, err := json.Marshal(what)
	if err == nil {
		k.out.Write(append(line, '\n'))
	}
}

// call asks the bus itself for something. What becomes of the answer is up to then, which may be
// nil.
func (k *keeper) call(then func(*dbus.Message), member string, arguments ...any) {
	id, err := k.bus.Call(&dbus.Message{
		Destination: dbus.Bus, Path: busPath, Interface: dbus.Bus, Member: member, Body: arguments,
	})
	if err == nil && then != nil {
		k.answers[id] = then
	}
}

// heard takes a message from the bus.
func (k *keeper) heard(m *dbus.Message) {
	switch {
	case m.Type == dbus.MethodCall:
		k.called(m)
	case m.Answers != 0:
		if then := k.answers[m.Answers]; then != nil {
			delete(k.answers, m.Answers)
			then(m)
		}
	case m.Type != dbus.Signal || m.Sender != dbus.Bus:
	case m.Member == "NameOwnerChanged" && m.Signature == "sss" && m.Body[2] == "":
		k.left(m.Body[0].(string))
	case m.Member == "NameAcquired" && m.Signature == "s" && m.Body[0] == serviceName:
		k.begin()
	case m.Member == "NameLost" && m.Signature == "s" && m.Body[0] == serviceName:
		k.end()
	}
}

// follow asks to be told of programs that leave the bus.
func (k *keeper) follow() {
	k.call(nil, "AddMatch", "type='signal',sender='org.freedesktop.DBus',path='/org/freedesktop/DBus',"+
		"interface='org.freedesktop.DBus',member='NameOwnerChanged',arg2=''")
}

// serve asks for the name. Where another program has it, the bus gives it to us after that one.
func (k *keeper) serve() {
	k.call(func(answer *dbus.Message) {
		if answer.Signature == "u" && answer.Body[0] == uint32(1) {
			k.begin()
		} else if !k.serving {
			k.say(map[string]bool{"serving": false})
		}
	}, "RequestName", serviceName, uint32(0))
}

// begin reads what was kept, once the name is ours.
func (k *keeper) begin() {
	if k.serving {
		return
	}
	k.serving = true
	if err := k.store.load(k.busID, k.now()); err != nil {
		fmt.Fprintln(os.Stderr, err)
	}
	k.closeAll(k.store.shorten(k.now()))
	k.say(map[string]bool{"serving": true})
	back := 0
	asked := map[string]bool{}
	for _, n := range k.store.list {
		if n.Critical && n.Unread && n.Open && k.rules.of(n.program()) == "" && back < maxBack {
			back++
			k.show(n, true)
		}
		if name := n.Sender; name != "" && !asked[name] {
			asked[name] = true
			k.call(func(answer *dbus.Message) {
				if answer.Err() != nil {
					k.left(name)
				}
			}, "GetNameOwner", name)
		}
	}
	k.changed()
	k.tidy()
}

// end writes everything down, when the name or the shell is gone.
func (k *keeper) end() {
	if !k.serving {
		return
	}
	k.save()
	k.serving, k.store.list = false, nil
	k.say(map[string]bool{"serving": false})
}

// changed has the shell told and the file written, by settle.
func (k *keeper) changed() { k.untold, k.unsaved = true, true }

// tell says how many are unread, and which came last.
func (k *keeper) tell() {
	k.untold = false
	if !k.serving {
		return
	}
	count, latest := 0, []*notice{}
	for _, n := range k.store.list {
		if n.Unread && !n.passing {
			count++
			if len(latest) < maxLatest {
				latest = append(latest, n)
			}
		}
	}
	k.say(map[string]any{"unread": count, "latest": latest})
}

// save writes the file, unless it is another one's now.
func (k *keeper) save() {
	k.unsaved = false
	if !k.serving {
		return
	}
	if err := k.store.save(k.busID); err != nil {
		// The error names the file and nothing that is in it.
		fmt.Fprintln(os.Stderr, "the notices cannot be kept:", err)
	}
}

// tidy lets go of what is too old, and of pictures without a notice.
func (k *keeper) tidy() {
	if gone := k.store.shorten(k.now()); len(gone) > 0 {
		k.closeAll(gone)
		k.changed()
	}
	used := map[string]bool{}
	for _, n := range k.store.list {
		used[n.Picture] = true
	}
	k.pictures.tidy(used, k.now())
}

// left forgets a program that has gone. Nobody would hear what is done with its notices.
func (k *keeper) left(name string) {
	if one := k.senders[name]; one != nil {
		k.held -= len(one.held)
		delete(k.senders, name)
	}
	for _, n := range k.store.list {
		if n.Sender == name {
			n.Sender, n.Actions = "", nil
			k.changed()
		}
	}
}

// refusal of a call that asks for too much.
func excess(call *dbus.Message) *dbus.Message {
	return call.Refuse("org.freedesktop.DBus.Error.LimitsExceeded", "Too many notices")
}

func (k *keeper) answer(reply *dbus.Message) {
	if reply != nil {
		k.bus.Send(reply)
	}
}

// signatures has the methods for programs and what each takes.
var signatures = map[string]string{
	"Notify": notifySignature, "CloseNotification": "u", "GetCapabilities": "", "GetServerInformation": "",
}

// called answers a call, or holds it until it is known who made it.
func (k *keeper) called(m *dbus.Message) {
	if m.Interface == "org.freedesktop.DBus.Introspectable" && m.Member == "Introspect" && m.Path == servicePath {
		k.answer(m.Reply(introspection))
		return
	}
	signature, known := signatures[m.Member]
	switch {
	case !known, m.Path != servicePath, m.Interface != serviceName && m.Interface != "", !k.serving:
		k.answer(m.Refuse("org.freedesktop.DBus.Error.UnknownMethod", "Unknown method"))
	case m.Signature != signature:
		k.answer(m.Refuse("org.freedesktop.DBus.Error.InvalidArgs", "Wrong arguments"))
	case m.Member == "GetCapabilities":
		// No markup: a program that knows that sends plain text.
		k.answer(m.Reply([]string{"actions", "body", "icon-static", "persistence"}))
	case m.Member == "GetServerInformation":
		k.answer(m.Reply("mgem", "MGEM", "1", "1.2"))
	default:
		k.hold(m)
	}
}

// hold does what a program asks for once it is known who that is.
func (k *keeper) hold(m *dbus.Message) {
	from := k.senders[m.Sender]
	if from == nil {
		from = &sender{}
		k.senders[m.Sender] = from
		k.call(func(answer *dbus.Message) {
			// One that has gone meanwhile stays unknown. Whatever name it gave could be another's.
			if answer.Signature == "u" {
				from.identity = identify(k.proc, answer.Body[0].(uint32))
			}
			from.known = true
			held := from.held
			from.held = nil
			if k.senders[m.Sender] == from {
				k.held -= len(held)
			}
			for _, one := range held {
				k.do(one, from)
			}
		}, "GetConnectionUnixProcessID", m.Sender)
	}
	switch {
	case from.known:
		k.do(m, from)
	case k.held >= maxHeld || len(from.held) >= maxHeldOne:
		k.answer(excess(m))
	default:
		k.held++
		from.held = append(from.held, m)
	}
}

func (k *keeper) do(m *dbus.Message, from *sender) {
	if !k.serving {
		k.answer(m.Refuse("org.freedesktop.DBus.Error.Failed", "Notices are not taken any more"))
		return
	}
	if m.Member == "Notify" {
		k.notify(m, from)
		return
	}
	// It is no error for a program to close what is closed.
	if n := k.store.find(m.Body[0].(uint32)); n != nil &&
		(n.Sender == m.Sender || from.found && n.App == from.app) {
		k.close(n, withdrawn)
		if n.passing {
			k.store.remove(n)
		}
		k.gone(n)
		k.changed()
	}
	k.answer(m.Reply())
}

func (k *keeper) notify(m *dbus.Message, from *sender) {
	n, look := read(m, from.identity, k.now())
	if !from.found {
		n.Name = ""
	}
	// The program has gone while it was asked who it is.
	if k.senders[m.Sender] != from {
		n.Sender, n.Actions = "", nil
	}
	choice := k.rules.of(n.program())
	if !k.each.passes(n.program(), k.now()) || !k.all.passes("", k.now()) {
		k.answer(excess(m))
		return
	}
	if replaced, _ := m.Body[1].(uint32); replaced != 0 {
		before := k.store.find(replaced)
		switch {
		// Some scripts choose a number themselves and always use that.
		case before == nil:
			n.ID = replaced
		case before.Sender == m.Sender, before.App == n.App && before.Name == n.Name && n.Name != "":
			n.ID, n.Rev = replaced, before.Rev+1
			k.store.remove(before)
			if before.Sender != "" && before.Sender != m.Sender {
				k.close(before, dismissed)
			}
		}
	}
	if n.ID == 0 {
		n.ID = k.store.free()
	}
	k.answer(m.Reply(n.ID))
	onScreen := choice != "keep" && (n.Critical || !k.rules.Quiet)
	if choice == "never" || n.passing && !onScreen {
		k.close(n, expired)
		k.gone(n)
		k.changed()
		return
	}
	k.closeAll(k.store.add(n, k.now()))
	k.changed()
	if onScreen {
		// Of one that changes all the time, or a program that says much, not all come.
		k.show(n, k.shown.passes(n.program(), k.now()))
	} else {
		k.gone(n)
	}
	k.pictures.want(n, look)
}

// show has a notice on the screen. One that is not to come there is changed if it is there.
func (k *keeper) show(n *notice, comes bool) {
	k.say(map[string]any{"show": n, "comes": comes, "passing": n.passing})
}

// gone has a notice taken off the screen.
func (k *keeper) gone(n *notice) { k.say(map[string]any{"gone": n.ID}) }

// close tells the program that nothing will come of a notice any more.
func (k *keeper) close(n *notice, why uint32) {
	if n.Sender != "" {
		k.signal(n, "NotificationClosed", why)
	}
	n.Sender, n.Actions, n.Open = "", nil, false
}

// closeAll is for notices that are not kept any longer.
func (k *keeper) closeAll(gone []*notice) {
	for _, n := range gone {
		k.close(n, expired)
		k.gone(n)
	}
}

// signal tells the program that sent a notice, and nobody else, what became of it.
func (k *keeper) signal(n *notice, member string, what any) {
	k.bus.Send(&dbus.Message{
		Type: dbus.Signal, Path: servicePath, Interface: serviceName, Member: member, Destination: n.Sender,
		Body: []any{n.ID, what},
	})
}

// picture takes a picture that is ready.
func (k *keeper) picture(found drawn) {
	if k.drawn++; k.drawn%tidyAfter == 0 {
		k.tidy()
	}
	n := k.store.find(found.id)
	if n == nil || n.Rev != found.rev {
		return
	}
	n.Picture, n.Themed = found.picture, found.themed
	k.show(n, false)
	k.changed()
}

// wish is what the shell asks for. ID and Rev say which notice was seen.
type wish struct {
	Do  string `json:"do"`
	ID  uint32 `json:"id"`
	Rev uint32 `json:"rev"`
	// Action is the place of the one that was chosen among those of the notice.
	Action int `json:"action"`
	rules
}

// asked does what a line from the shell asks for:
//
//	rules    the person's choices, before all else and whenever they change
//	act      an action was chosen
//	away     the notice was put away on the screen
//	over     its time on the screen is over
//	read     it was looked at
//	readAll  all are to be taken as read
//	delete   it is to be deleted
func (k *keeper) asked(line string) {
	var w wish
	if json.Unmarshal([]byte(line), &w) != nil {
		return
	}
	switch w.Do {
	case "rules":
		k.rules = w.rules
		if !k.ruled {
			k.ruled = true
			k.serve()
		}
		return
	case "readAll":
		for _, n := range k.store.list {
			if n.Unread && !n.passing {
				n.Unread = false
				k.gone(n)
			}
		}
		k.changed()
		return
	}
	n := k.store.find(w.ID)
	// Another text may have taken its place since it was seen.
	if n == nil || n.Rev != w.Rev {
		return
	}
	switch w.Do {
	case "act":
		if w.Action < 0 || w.Action >= len(n.Actions) {
			return
		}
		n.Unread = false
		k.signal(n, "ActionInvoked", n.Actions[w.Action].Key)
		if !n.Resident {
			k.close(n, dismissed)
		}
	case "away":
		n.Unread = false
		k.close(n, dismissed)
	case "over":
		if !n.passing {
			return
		}
		k.close(n, expired)
	case "read":
		n.Unread = false
	case "delete":
		k.close(n, dismissed)
		k.store.remove(n)
	default:
		return
	}
	if n.passing && n.Sender == "" {
		k.store.remove(n)
	}
	k.gone(n)
	k.changed()
}
