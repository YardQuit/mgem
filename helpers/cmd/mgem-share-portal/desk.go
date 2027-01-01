// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"cmp"
	"context"
	"errors"
	"fmt"
	"os"
	"path"
	"path/filepath"
	"slices"
	"strings"
	"sync"
	"time"

	"mgem/helpers/internal/dbus"
	"mgem/helpers/internal/permissions"
	"mgem/helpers/internal/portal"
	"mgem/helpers/internal/shown"
)

// What a program can ask for, each a bit of a number: kinds of sources, and what becomes of the pointer.
const (
	screens = uint32(1)
	windows = uint32(2)

	hidden   = uint32(1)
	embedded = uint32(2)
)

// What the portal is told of a call: that it was done, or that the person did not want it.
const (
	done = uint32(0)
	left = uint32(1)
)

// How many sessions there can be at a time, which a program makes without the person seeing it, and how many of one
// program.
const (
	mostSessions = 64
	mostOfOne    = 8
)

// limits are how long a desk waits.
type limits struct {
	// patience is how long a question stays without an answer, and beginning how long Hyprland's portal may take.
	patience, beginning time.Duration
	// fresh is how long what the portal has kept counts after it has handed it over, as the Permissions page does not
	// show it from then on.
	fresh time.Duration
	// settling is how long the portal may take to write what it keeps of a sharing that has ended.
	settling time.Duration
}

// usual are those of each new desk. Tests shorten them.
var usual = limits{patience: 5 * time.Minute, beginning: 15 * time.Second, fresh: 10 * time.Second,
	settling: 5 * time.Second}

// lasting is the one way to share again that is offered: until it is taken back. What is to hold until the program ends
// the portal keeps to itself, so it could be neither shown nor taken back.
const lasting = uint32(2)

// wishes are what a program has asked for in a session.
type wishes struct {
	types, cursor uint32
	// persist is how long it wants to share the same again without a question, such as lasting, or 0 for never.
	persist uint32
	// kept is what the portal has kept for that from the last time, or empty, and since when it has handed it over.
	kept  string
	since time.Time
}

// session is one of a program, which shares one thing at the most.
type session struct {
	path dbus.ObjectPath
	id   string
	// wants is nil until the program has said it.
	wants *wishes
	// start is the handle of the call that begins the sharing, and cancel ends that. The portal calls it once, and
	// closes the session when it has come to nothing.
	start  dbus.ObjectPath
	cancel context.CancelFunc
	// owner is the Hyprland's portal that has a session for it, or empty.
	owner string
	// shared is what the bar shows of it, and choice what it is, once it is shared.
	shared *entry
	choice choice
	// ended is closed when nothing is left of it, and is nil before it is to end.
	ended chan struct{}
}

// maker tells the programs apart: by their ID, or by the folder of the path, which has their name on the bus.
func (s *session) maker() string { return cmp.Or(s.id, path.Dir(string(s.path))) }

// desk has the sessions of all programs.
type desk struct {
	limits
	bus   asker
	send  func(*dbus.Message)
	queue *portal.Queue
	bar   *bar
	// show puts a question to the person. A test has its own, as for what is known of Hyprland.
	show func(ctx context.Context, q question) (answer, error)
	look func() (facts, error)
	may  func() error
	tell func([]entry)
	warn func(who string, why error)
	stop func()

	// turn is held by the one that begins, as what it has chosen is handed on by way of Hyprland's portal.
	turn sync.Mutex

	lock     sync.Mutex
	sessions map[dbus.ObjectPath]*session
	// asks has the IDs of the programs that the person has stopped. What is kept for them does not count until the
	// person has allowed it again.
	asks map[string]int
	// stops counts how often the person has stopped something. asks has the number of the last time for each.
	stops int
	// offered is what TakeChoice returns next, or empty.
	offered string
	last    int
}

// newDesk returns one that asks others over bus and answers calls with send.
func newDesk(bus asker, send func(*dbus.Message)) *desk {
	d := &desk{limits: usual, bus: bus, send: send, queue: portal.NewQueue(send), show: show, look: look, may: mayBegin,
		tell: tellEnded, warn: tellFailed, stop: stopHyprlands, sessions: map[dbus.ObjectPath]*session{},
		asks: map[string]int{}}
	d.bar = newBar(d.stopNumber)
	return d
}

var (
	errTaken   = errors.New("it was taken back")
	errSession = errors.New("there is no such session, or it is not its turn")
	errStopped = errors.New("the person has stopped it meanwhile")
)

// take answers a call, or begins what answers it later.
func (d *desk) take(m *dbus.Message) {
	switch m.Member {
	case "CreateSession":
		d.create(m)
	case "SelectSources":
		d.choose(m)
	case "Start":
		d.begin(m)
	case "Close":
		if m.Interface == portal.SessionInterface {
			d.closeSession(m)
		} else {
			d.closeRequest(m)
		}
	case "EndAll":
		ended := d.endAll(true)
		go func() {
			ended()
			d.send(m.Reply())
		}()
	case "EndOf":
		id := m.Body[0].(string)
		d.askNext([]string{id})
		wait := d.endThose(func(s *session) bool { return s.id == id })
		go func() {
			wait()
			ctx, cancel := context.WithTimeout(context.Background(), d.settling)
			defer cancel()
			if err := d.bus.Settled(ctx); err != nil {
				d.send(m.Refuse("org.freedesktop.DBus.Error.Failed", "the desktop portal: "+err.Error()))
				return
			}
			d.send(m.Reply())
		}()
	case "TakeChoice":
		d.lock.Lock()
		defer d.lock.Unlock()
		d.send(m.Reply(d.offered))
		d.offered = ""
	}
}

func (d *desk) create(m *dbus.Message) {
	d.lock.Lock()
	defer d.lock.Unlock()
	s := &session{path: m.Body[1].(dbus.ObjectPath), id: m.Body[2].(string)}
	same := 0
	for _, other := range d.sessions {
		if s.maker() == other.maker() {
			same++
		}
	}
	if d.sessions[s.path] != nil || len(d.sessions) >= mostSessions || same >= mostOfOne {
		d.send(portal.Refuse(m, s.id, errors.New("too many sessions, or one that is there already")))
		return
	}
	d.sessions[s.path] = s
	d.send(m.Reply(done, dbus.Dict{}))
}

// choose notes what a program wants. The person is asked when it begins, as it can still be taken back until then.
func (d *desk) choose(m *dbus.Message) {
	id := m.Body[2].(string)
	values, err := m.Plain()
	if err != nil {
		d.send(portal.Refuse(m, id, err))
		return
	}
	options := values[3].(map[string]any)
	number := func(name string, usual uint32) uint32 {
		if given, is := options[name].(uint32); is {
			return given
		}
		return usual
	}
	w := &wishes{types: number("types", screens) & (screens | windows), cursor: number("cursor_mode", hidden),
		persist: min(number("persist_mode", 0), 2)}
	if w.types == 0 {
		w.types = screens
	}
	if w.cursor != embedded {
		w.cursor = hidden
	}
	from, _ := options["restore_data"].([]any)
	if len(from) == 3 && from[0] == keeper && from[1] == uint32(version) {
		w.kept, _ = from[2].(string)
		w.since = time.Now()
	}
	d.lock.Lock()
	defer d.lock.Unlock()
	s := d.sessions[m.Body[1].(dbus.ObjectPath)]
	if s == nil || s.start != "" {
		d.send(portal.Refuse(m, id, errSession))
		return
	}
	s.wants = w
	d.send(m.Reply(done, dbus.Dict{}))
}

// begin shares what the person chooses, or what they have allowed to be shared again.
func (d *desk) begin(m *dbus.Message) {
	d.lock.Lock()
	s := d.sessions[m.Body[1].(dbus.ObjectPath)]
	if s == nil || s.wants == nil || s.start != "" {
		d.lock.Unlock()
		d.send(portal.Refuse(m, m.Body[2].(string), errSession))
		return
	}
	s.start = m.Body[0].(dbus.ObjectPath)
	ctx, cancel := context.WithCancel(context.Background())
	s.cancel = cancel
	kept := ""
	if s.id != "" && s.wants.persist == lasting && d.asks[s.id] == 0 && time.Since(s.wants.since) < d.fresh {
		kept = s.wants.kept
	}
	d.lock.Unlock()
	go func() {
		if kept != "" {
			reply, err := d.again(ctx, s, m, kept)
			if err == nil {
				d.send(reply)
				return
			}
			if d.hasEnded(s) || ctx.Err() != nil {
				d.send(portal.Refuse(m, s.id, err))
				return
			}
			// The screen is not there, or nothing may be shared now, which holds for a question too.
		}
		// The person has not said no then, so nobody has to wait for that once the screen is open again.
		if err := d.mayAsk(ctx, s); err != nil {
			d.send(portal.Refuse(m, s.id, err))
			return
		}
		d.queue.Add(&portal.Question{Call: m, ID: s.id, Put: func(shown context.Context) (*dbus.Message, bool, error) {
			shown, end := context.WithCancel(shown)
			defer end()
			defer context.AfterFunc(ctx, end)()
			return d.ask(shown, s, m)
		}})
		if ctx.Err() != nil {
			// It was taken back before it was in the queue.
			d.queue.TakeBack(s.start)
		}
	}()
}

func (d *desk) hasEnded(s *session) bool {
	d.lock.Lock()
	defer d.lock.Unlock()
	return s.ended != nil
}

// again shares the screen that the person has allowed to be shared without a question.
func (d *desk) again(ctx context.Context, s *session, m *dbus.Message, kept string) (*dbus.Message, error) {
	there, err := d.look()
	if err != nil {
		return nil, err
	}
	c, known := there.again(kept)
	if !known || s.wants.types&screens == 0 {
		return nil, errNotThere
	}
	return d.share(ctx, s, m, c, leave{used: true, keep: true})
}

// mayAsk returns why the person cannot be asked now, or nil. They are told where they may sit there and wait for the
// question.
func (d *desk) mayAsk(ctx context.Context, s *session) error {
	err := d.may()
	if errors.Is(err, errSilent) {
		who, _ := d.who(ctx, s)
		go d.warn(who, err)
	}
	return err
}

// ask has the person choose, and shares that.
func (d *desk) ask(ctx context.Context, s *session, m *dbus.Message) (*dbus.Message, bool, error) {
	if err := d.mayAsk(ctx, s); err != nil {
		return nil, false, err
	}
	there, err := d.look()
	if err != nil {
		return nil, false, err
	}
	asker, named := d.who(ctx, s)
	q := there.question(asker, named, s)
	ctx, cancel := context.WithTimeoutCause(ctx, d.patience, errors.New("nobody has answered"))
	defer cancel()
	given, err := d.show(ctx, q)
	switch {
	case err != nil:
		return nil, false, err
	case given.Answer == "cancel":
		return m.Reply(left, dbus.Dict{}), false, nil
	case given.Answer != "share":
		return nil, false, fmt.Errorf("no answer: %q", given.Answer)
	}
	d.lock.Lock()
	stops := d.stops
	d.lock.Unlock()
	c, err := there.pick(given.choice)
	if err != nil {
		return nil, false, err
	}
	reply, err := d.share(ctx, s, m, c, leave{keep: given.Again && q.Again && c.whole(), stops: stops})
	return reply, err == nil, err
}

// leave is that to share a screen without a question: whether it is used now, and whether the portal is to keep it for
// the next time. stops is how often the person had stopped something when they gave it.
type leave struct {
	used, keep bool
	stops      int
}

// share has Hyprland's portal share a choice and returns the answer for the program. The person is told when that
// fails, unless a question comes next.
func (d *desk) share(ctx context.Context, s *session, m *dbus.Message, c picked, by leave) (*dbus.Message, error) {
	d.turn.Lock()
	defer d.turn.Unlock()
	who, _ := d.who(ctx, s)
	reply, err := d.shareAs(ctx, s, m, c, by, who)
	known := slices.ContainsFunc([]error{errTaken, errStopped, errLocked, errPassword, errAway},
		func(one error) bool { return errors.Is(err, one) })
	if err != nil && !known && ctx.Err() == nil && (!by.used || d.hasEnded(s)) {
		go d.warn(who, err)
	}
	return reply, err
}

// shareAs is share for a program that the person knows as who.
func (d *desk) shareAs(ctx context.Context, s *session, m *dbus.Message, c picked, by leave,
	who string) (*dbus.Message, error) {
	ctx, cancel := context.WithTimeoutCause(ctx, d.beginning, errors.New("Hyprland's portal does not answer"))
	defer cancel()
	check := func() (resolved, error) {
		if err := cmp.Or(context.Cause(ctx), d.may()); err != nil {
			return resolved{}, err
		}
		there, err := d.look()
		if err != nil {
			return resolved{}, err
		}
		return there.resolve(c)
	}
	what, err := check()
	if err != nil {
		return nil, err
	}
	owner, err := d.bus.Owner(ctx, hyprlandsName)
	if err != nil {
		return nil, err
	}
	d.lock.Lock()
	if s.ended != nil {
		d.lock.Unlock()
		return nil, errTaken
	}
	d.offered, s.owner = what.wire, owner
	d.lock.Unlock()
	streams, err := open(ctx, d.bus, owner, s, m, c.choice, func() bool {
		d.lock.Lock()
		defer d.lock.Unlock()
		return d.offered == ""
	})
	d.lock.Lock()
	d.offered = ""
	d.lock.Unlock()
	if err == nil {
		// It is in the list before this, so that no event of Hyprland and no lock is missed.
		d.lock.Lock()
		if s.ended == nil {
			d.last++
			s.choice, s.shared = c.choice, &entry{d.last, who, what.what, time.Now().Unix()}
			d.showAll()
		}
		d.lock.Unlock()
		_, err = check()
	}
	d.lock.Lock()
	if err == nil && s.ended != nil {
		err = errTaken
	}
	if err == nil && by.used && d.asks[s.id] > 0 {
		err = errStopped
	}
	// What the person has stopped since then counts, and not the leave.
	by.keep = by.keep && d.asks[s.id] <= by.stops
	if err == nil && by.keep {
		delete(d.asks, s.id)
	}
	var closed <-chan struct{}
	if err != nil {
		closed = d.endInner(s)
	}
	d.lock.Unlock()
	if err != nil {
		<-closed
		return nil, err
	}
	results := dbus.Dict{"streams": streams}
	if by.keep {
		results["persist_mode"] = s.wants.persist
		results["restore_data"] = portal.Argument("(suv)", []any{keeper, version,
			[]any{"s", what.screen.keep()}})
	}
	return m.Reply(done, results), nil
}

// who returns what the person is told of who asks, and whether that is an ID. A program without one is called by its
// file, which another program can have the name of.
func (d *desk) who(ctx context.Context, s *session) (string, bool) {
	if s.id != "" {
		return portal.Called(s.id), true
	}
	// The path of a session has the name on the bus of the program, as 1_23 for :1.23.
	parts := strings.Split(string(s.path), "/")
	if len(parts) < 2 {
		return portal.Called(""), false
	}
	ctx, cancel := context.WithTimeout(ctx, time.Second)
	defer cancel()
	reply, err := d.bus.AskBus(ctx, "GetConnectionUnixProcessID", ":"+strings.ReplaceAll(parts[len(parts)-2], "_", "."))
	if err != nil || reply.Signature != "u" {
		return portal.Called(""), false
	}
	file, err := os.Readlink(fmt.Sprintf("/proc/%d/exe", reply.Body[0].(uint32)))
	if name := shown.Text(filepath.Base(file), 40, 1); err == nil && name != "" {
		return name, false
	}
	return portal.Called(""), false
}

// closeRequest takes back the beginning of a sharing. The program hears of it as the answer to Start.
func (d *desk) closeRequest(m *dbus.Message) {
	d.lock.Lock()
	for _, s := range d.sessions {
		if s.start == m.Path {
			s.cancel()
		}
	}
	d.lock.Unlock()
	d.queue.Close(m)
}

// closeSession ends the session that is called, as when its program has ended.
func (d *desk) closeSession(m *dbus.Message) {
	d.lock.Lock()
	s := d.sessions[m.Path]
	d.lock.Unlock()
	if s == nil {
		d.send(m.Refuse("org.freedesktop.DBus.Error.UnknownObject", "No such session"))
		return
	}
	ended := d.endSession(s, false)
	go func() {
		<-ended
		d.send(m.Reply())
	}()
}

// endSession ends a session and all that it does, and tells the portal where that does not know it yet. What is
// returned is closed when nothing is shared in it any longer.
func (d *desk) endSession(s *session, tell bool) <-chan struct{} {
	d.lock.Lock()
	defer d.lock.Unlock()
	delete(d.sessions, s.path)
	if s.cancel != nil {
		s.cancel()
	}
	ended := d.endInner(s)
	if tell {
		d.send(&dbus.Message{Type: dbus.Signal, Path: s.path, Interface: portal.SessionInterface, Member: "Closed"})
	}
	return ended
}

// endInner ends what Hyprland's portal has of a session. It is called with the lock.
func (d *desk) endInner(s *session) <-chan struct{} {
	if s.ended != nil {
		return s.ended
	}
	s.ended = make(chan struct{})
	if s.shared != nil {
		s.shared = nil
		d.showAll()
	}
	if s.owner == "" {
		close(s.ended)
		return s.ended
	}
	owner := s.owner
	go func() {
		ctx, cancel := context.WithTimeout(context.Background(), closing)
		defer cancel()
		err := closeSession(ctx, d.bus, owner, s.path)
		if errors.Is(err, context.DeadlineExceeded) {
			// It hangs, and could go on with what it sends.
			fmt.Fprintln(os.Stderr, "Hyprland's portal is stopped:", err)
			d.stop()
		}
		close(s.ended)
	}()
	return s.ended
}

// endThose ends the sessions for which a question is answered with yes, and returns what waits for that.
func (d *desk) endThose(which func(*session) bool) func() {
	d.lock.Lock()
	var those []*session
	for _, s := range d.sessions {
		if which(s) {
			those = append(those, s)
		}
	}
	d.lock.Unlock()
	var all []<-chan struct{}
	for _, s := range those {
		all = append(all, d.endSession(s, true))
	}
	return func() {
		for _, ended := range all {
			<-ended
		}
	}
}

// stopThose does the same where the person ends it. What is kept for these programs is taken away as well.
func (d *desk) stopThose(which func(*session) bool) func() {
	d.lock.Lock()
	var ids []string
	for _, s := range d.sessions {
		if s.id != "" && which(s) && (s.shared != nil || s.wants != nil && s.wants.kept != "") {
			ids = append(ids, s.id)
		}
	}
	d.lock.Unlock()
	d.askNext(ids)
	wait := d.endThose(which)
	if len(ids) > 0 {
		go d.forget(ids)
	}
	return wait
}

// askNext has programs ask the next time, whatever the portal has kept for them.
func (d *desk) askNext(ids []string) {
	d.lock.Lock()
	defer d.lock.Unlock()
	d.stops++
	for _, id := range ids {
		d.asks[id] = d.stops
	}
	for _, s := range d.sessions {
		if s.wants != nil && d.asks[s.id] > 0 {
			s.wants.kept = ""
		}
	}
}

// forget takes away what the portal keeps for these programs, which it writes anew when a sharing ends. It holds also
// when this program has ended, and the Permissions page shows it.
func (d *desk) forget(ids []string) {
	ctx, cancel := context.WithTimeout(context.Background(), d.settling)
	defer cancel()
	err := d.bus.Settled(ctx)
	if err == nil {
		err = d.forgetNow(ids)
	}
	if err != nil {
		fmt.Fprintln(os.Stderr, "what is kept of sharing is still there:", err)
	}
}

func (d *desk) forgetNow(ids []string) error {
	store, err := permissions.Open()
	if err != nil {
		return err
	}
	defer store.Close()
	for _, id := range ids {
		d.lock.Lock()
		again := d.asks[id] == 0
		d.lock.Unlock()
		if again {
			continue // The person has allowed it anew meanwhile.
		}
		if err := store.ForgetAll("screencast", id); err != nil {
			return err
		}
	}
	return nil
}

// endAll ends all sessions and questions, and returns what waits for that. When it is for the lock, the person is told
// of it once the screen is open.
func (d *desk) endAll(locks bool) func() {
	all := func(*session) bool { return true }
	if !locks {
		defer d.queue.Drop()
		return d.endThose(all)
	}
	if was := d.list(); len(was) > 0 {
		go d.tell(was)
	}
	defer d.queue.Drop()
	return d.stopThose(all)
}

// end is endAll for when this program ends.
func (d *desk) end() {
	wait := d.endAll(false)
	d.queue.End()
	wait()
}

// stopNumber ends what the bar knows by a number, or all that is shared with 0.
func (d *desk) stopNumber(number int) {
	d.stopThose(func(s *session) bool { return s.shared != nil && (number == 0 || s.shared.Number == number) })
}

// lost ends what was shared when Hyprland's portal has ended.
func (d *desk) lost() {
	d.endThose(func(s *session) bool { return s.shared != nil })
}

// heard ends what is shared of a window that closes or a screen that goes. Hyprland's portal would say nothing of it,
// and send the last picture on.
func (d *desk) heard(event, about string) {
	switch event {
	case "closewindow":
		d.endThose(func(s *session) bool { return s.shared != nil && s.choice.Window == "0x"+about })
	case "monitorremoved":
		d.endThose(func(s *session) bool { return s.shared != nil && s.choice.Screen != "" && s.choice.Screen == about })
	}
}

func (d *desk) list() []entry {
	d.lock.Lock()
	defer d.lock.Unlock()
	return d.listed()
}

// listed returns all that is shared, the oldest first. It is called with the lock, as is showAll.
func (d *desk) listed() []entry {
	list := []entry{}
	for _, s := range d.sessions {
		if s.shared != nil {
			list = append(list, *s.shared)
		}
	}
	slices.SortFunc(list, func(one, other entry) int { return one.Number - other.Number })
	return list
}

func (d *desk) showAll() { d.bar.show(d.listed()) }
