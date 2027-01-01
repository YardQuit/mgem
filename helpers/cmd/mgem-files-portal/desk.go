// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"context"
	"errors"
	"fmt"
	"os"
	"sync"
	"time"

	"mgem/helpers/internal/dbus"
	"mgem/helpers/internal/portal"
)

// What the portal is told of a request: that something was chosen, that the person did not want to, or that it
// ended in another way.
const (
	chosen = uint32(0)
	left   = uint32(1)
	failed = uint32(2)
)

// How many windows there can be at once, and how many of one program. Each is a process of its own. Programs
// without an ID count as one.
const (
	mostWindows = 8
	mostOfOne   = 4
)

// lastWait is how long the end of this program waits for the windows.
const lastWait = 4 * time.Second

// desk has a window for each request. There is no pause after one that came to nothing: who cancels often
// tries again at once, and a program can open windows of its own anyway.
type desk struct {
	send func(*dbus.Message)
	// ask puts a request to the person. A test has its own.
	ask    func(ctx context.Context, w wish, a *answer) error
	places *places

	lock sync.Mutex
	open map[dbus.ObjectPath]*request
	// over is whether this program ends, so that nothing more is shown.
	over bool
}

// request is one whose window is open.
type request struct {
	id string
	// cancel ends it, and ended is closed when nothing is left of it.
	cancel context.CancelFunc
	ended  chan struct{}
}

func newDesk(send func(*dbus.Message)) *desk {
	window := portal.NewWindow("chooser.qml")
	return &desk{send: send, places: &places{path: placesFile()}, open: map[dbus.ObjectPath]*request{},
		ask: func(ctx context.Context, w wish, a *answer) error { return window.Ask(ctx, w, a) }}
}

var (
	errFull   = errors.New("too many windows for files are open")
	errOver   = errors.New("this program ends")
	errTwice  = errors.New("there is a request with this handle")
	errLocked = errors.New("the screen is locked")
)

// take answers a call, or opens the window for it, which is answered later. What the call asks for is read then, too:
// that can take a while, and other programs wait behind this.
func (d *desk) take(m *dbus.Message) {
	if m.Member == "Close" {
		d.close(m)
		return
	}
	handle, id := m.Body[0].(dbus.ObjectPath), m.Body[1].(string)
	d.lock.Lock()
	defer d.lock.Unlock()
	same := 0
	for _, r := range d.open {
		if r.id == id {
			same++
		}
	}
	var err error
	switch {
	case d.over:
		err = errOver
	case d.open[handle] != nil:
		err = errTwice
	case len(d.open) >= mostWindows || same >= mostOfOne:
		err = errFull
	}
	if err != nil {
		d.refuse(m, err)
		return
	}
	ctx, cancel := context.WithCancel(context.Background())
	r := &request{id: id, cancel: cancel, ended: make(chan struct{})}
	d.open[handle] = r
	go func() {
		defer close(r.ended)
		defer cancel()
		d.answer(ctx, m)
		d.lock.Lock()
		defer d.lock.Unlock()
		delete(d.open, handle)
	}()
}

// refuse tells that a request has failed.
func (d *desk) refuse(m *dbus.Message, err error) {
	fmt.Fprintf(os.Stderr, "%s for %q: %v\n", m.Member, m.Body[1], err)
	d.send(m.Reply(failed, dbus.Dict{}))
}

// answer has the person choose, and tells the portal what came of it.
func (d *desk) answer(ctx context.Context, m *dbus.Message) {
	asked, err := read(m)
	if err != nil {
		d.refuse(m, err)
		return
	}
	d.places.begin(asked)
	var given answer
	err = d.ask(ctx, asked.wish, &given)
	if err == nil && given.End == "locked" {
		err = errLocked
	}
	var result dbus.Dict
	if err == nil && given.End != "left" {
		result, err = asked.result(given)
	}
	// Taken back after it was chosen and before this.
	if ctx.Err() != nil {
		err = context.Cause(ctx)
	}
	switch {
	case err != nil:
		d.refuse(m, err)
	case given.End == "left":
		d.send(m.Reply(left, dbus.Dict{}))
	default:
		d.places.keep(asked.wish.Asker, given)
		d.send(m.Reply(chosen, result))
	}
}

// close ends the request with the handle that is called, and answers once nothing is left of it.
func (d *desk) close(m *dbus.Message) {
	d.lock.Lock()
	r := d.open[m.Path]
	d.lock.Unlock()
	if r == nil {
		d.send(m.Refuse("org.freedesktop.DBus.Error.UnknownObject", "No such request"))
		return
	}
	r.cancel()
	go func() {
		<-r.ended
		d.send(m.Reply())
	}()
}

// drop ends all requests, when nobody waits for them any longer.
func (d *desk) drop() {
	d.lock.Lock()
	defer d.lock.Unlock()
	for _, r := range d.open {
		r.cancel()
	}
}

// end ends all requests and waits for that. No window is opened after it.
func (d *desk) end() {
	d.lock.Lock()
	d.over = true
	var open []*request
	for _, r := range d.open {
		r.cancel()
		open = append(open, r)
	}
	d.lock.Unlock()
	// A drive that does not answer keeps nobody here.
	late := time.After(lastWait)
	for _, r := range open {
		select {
		case <-r.ended:
		case <-late:
			return
		}
	}
}
