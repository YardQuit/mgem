// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"context"
	"errors"
	"fmt"
	"os"
	"slices"
	"sync"
	"time"

	"mgem/helpers/internal/dbus"
	"mgem/helpers/internal/portal"
)

// What the portal is told of a question that was answered: that the program may, or may not. It keeps both.
const (
	allowed = uint32(0)
	denied  = uint32(1)
)

// mostWaiting is how many questions wait for the one that is shown. The portal has a thread for each.
const mostWaiting = 4

// How long a program may be kept from asking again when its questions come to nothing, and how long it
// is at most until the next question of another is shown, which waits meanwhile.
const (
	longestPause = 5 * time.Minute
	longestRest  = 30 * time.Second
)

// desk shows the questions, one at a time and in the order that they came. Of each program only one waits, so
// that the others get their turn however often it asks.
type desk struct {
	send func(*dbus.Message)
	// show puts a question to the person, as show does. A test has its own, and its own clock.
	show  func(ctx context.Context, q question) (answer, error)
	now   func() time.Time
	after func(time.Duration, func())

	lock sync.Mutex
	// current is the request whose question is shown, or nil.
	current *request
	waiting []*request
	// pauses has, by their IDs, the programs whose last questions came to nothing. rest is between the
	// questions of all.
	pauses map[string]*portal.Pause
	rest   portal.Pause
	// over is whether this program ends, so that nothing more is shown.
	over bool
}

// request is a call that waits for its answer.
type request struct {
	call     *dbus.Message
	question question
	// handle is what the portal calls it when it takes it back, and id is the program's.
	handle dbus.ObjectPath
	id     string
	// cancel ends the question, and ended is closed when nothing is left of it.
	cancel context.CancelFunc
	ended  chan struct{}
}

func newDesk(send func(*dbus.Message)) *desk {
	return &desk{send: send, show: show, now: time.Now, after: func(wait time.Duration, run func()) { time.AfterFunc(wait, run) },
		pauses: map[string]*portal.Pause{}, rest: portal.Pause{Longest: longestRest}}
}

var (
	errSame  = errors.New("another question of it waits already")
	errPause = errors.New("its last question has come to nothing just now")
	errFull  = errors.New("too many questions wait")
	errOver  = errors.New("this program ends")
	errTaken = errors.New("it was taken back")
)

// take answers a call, or puts its question with those that wait.
func (d *desk) take(m *dbus.Message) {
	d.lock.Lock()
	defer d.lock.Unlock()
	if m.Member == "Close" {
		d.close(m)
		return
	}
	r := &request{call: m, handle: m.Body[0].(dbus.ObjectPath), id: m.Body[1].(string)}
	same := func(other *request) bool { return other.id == r.id }
	q, err := read(m)
	switch {
	case err != nil:
	case d.over:
		err = errOver
	case slices.ContainsFunc(d.waiting, same):
		err = errSame
	case d.held(r.id) > 0:
		err = errPause
	case len(d.waiting) == mostWaiting && !d.makeRoom(r.id):
		err = errFull
	}
	if err != nil {
		d.refuse(r, err)
		return
	}
	r.question = q
	d.waiting = append(d.waiting, r)
	d.next()
}

// makeRoom takes the newest question away whose program has had one that came to nothing, for a program of which that
// is not so. Otherwise a few IDs that ask all the time would keep out all others. It reports whether there was one.
func (d *desk) makeRoom(id string) bool {
	if d.pauses[id] != nil {
		return false
	}
	for at := len(d.waiting) - 1; at >= 0; at-- {
		if d.pauses[d.waiting[at].id] != nil {
			d.refuse(d.waiting[at], errFull)
			d.waiting = slices.Delete(d.waiting, at, at+1)
			return true
		}
	}
	return false
}

// refuse tells that there is no answer, which the portal does not keep.
func (d *desk) refuse(r *request, err error) {
	fmt.Fprintf(os.Stderr, "the question of %q: %v\n", r.id, err)
	d.send(r.call.Refuse("org.freedesktop.DBus.Error.Failed", err.Error()))
}

// held returns how long a program is kept from asking still, or 0.
func (d *desk) held(id string) time.Duration {
	if pause := d.pauses[id]; pause != nil {
		return pause.Left(d.now())
	}
	return 0
}

// next shows the question that has waited longest, unless there is one or it is too soon for all of them.
func (d *desk) next() {
	if d.current != nil || len(d.waiting) == 0 {
		return
	}
	soonest, at := time.Duration(-1), 0
	for i, r := range d.waiting {
		if left := max(d.rest.Left(d.now()), d.held(r.id)); soonest < 0 || left < soonest {
			soonest, at = left, i
		}
	}
	if soonest > 0 {
		d.after(soonest, func() {
			d.lock.Lock()
			defer d.lock.Unlock()
			d.next()
		})
		return
	}
	r := d.waiting[at]
	d.waiting = slices.Delete(d.waiting, at, at+1)
	ctx, cancel := context.WithCancel(context.Background())
	r.cancel, r.ended = cancel, make(chan struct{})
	d.current = r
	go func() {
		defer cancel()
		given, err := d.show(ctx, r.question)
		d.finish(ctx, r, given, err)
	}()
}

// finish answers a request with what came of its question.
func (d *desk) finish(ctx context.Context, r *request, given answer, err error) {
	d.lock.Lock()
	defer d.lock.Unlock()
	var result dbus.Dict
	switch {
	case ctx.Err() != nil:
		// Also when the answer was there just before.
		err = errTaken
	case err != nil:
	case given.Answer == "allow":
		result, err = r.question.result(given.Chosen)
	case given.Answer != "deny":
		err = fmt.Errorf("no answer: %q", given.Answer)
	}
	if err != nil || given.Answer == "deny" {
		d.lengthen(r.id)
	}
	switch {
	case err != nil:
		d.refuse(r, err)
	case given.Answer == "deny":
		d.send(r.call.Reply(denied, dbus.Dict{}))
	default:
		d.send(r.call.Reply(allowed, result))
	}
	d.current = nil
	close(r.ended)
	d.next()
}

// lengthen begins the pauses after a question that came to nothing.
func (d *desk) lengthen(id string) {
	now := d.now()
	for other, pause := range d.pauses {
		if pause.Over(now) {
			delete(d.pauses, other)
		}
	}
	if d.pauses[id] == nil {
		d.pauses[id] = &portal.Pause{Longest: longestPause}
	}
	d.pauses[id].Lengthen(now)
	d.rest.Lengthen(now)
}

// close takes back the request with the handle that is called, and answers once nothing is left of it.
func (d *desk) close(m *dbus.Message) {
	if r := d.current; r != nil && r.handle == m.Path {
		r.cancel()
		go func() {
			<-r.ended
			d.send(m.Reply())
		}()
		return
	}
	at := slices.IndexFunc(d.waiting, func(r *request) bool { return r.handle == m.Path })
	if at < 0 {
		d.send(m.Refuse("org.freedesktop.DBus.Error.UnknownObject", "No such request"))
		return
	}
	d.refuse(d.waiting[at], errTaken)
	d.waiting = slices.Delete(d.waiting, at, at+1)
	d.send(m.Reply())
}

// drop ends all questions, when nobody waits for them any longer.
func (d *desk) drop() {
	d.lock.Lock()
	defer d.lock.Unlock()
	d.dropAll()
}

func (d *desk) dropAll() {
	for _, r := range d.waiting {
		d.refuse(r, errTaken)
	}
	d.waiting = nil
	if d.current != nil {
		d.current.cancel()
	}
}

// end ends all questions. None is shown after it.
func (d *desk) end() {
	d.lock.Lock()
	d.over = true
	d.dropAll()
	r := d.current
	d.lock.Unlock()
	if r != nil {
		<-r.ended
	}
}
