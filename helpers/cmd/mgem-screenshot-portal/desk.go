// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"net/url"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"sync"
	"time"

	"mgem/helpers/internal/dbus"
)

// What the portal is told of a request: that there is what was asked for, that the person did not
// want it, or that it ended in another way.
const (
	done   = uint32(0)
	left   = uint32(1)
	failed = uint32(2)
)

// The targets a program can ask for, as the portal numbers them.
const (
	targetScreen = uint32(1) << iota
	targetWindow
	targetArea
	targetUsedWindow
)

// facts are the properties of the interface. The portal asks the person about pictures without a
// choice only from version 2 on.
var facts = dbus.Dict{
	"version":          uint32(3),
	"AvailableTargets": targetScreen | targetWindow | targetArea | targetUsedWindow,
}

// mostKept is how many pictures are kept for the programs that asked. They take up memory.
const mostKept = 8

// desk takes the requests, one at a time.
type desk struct {
	send func(*dbus.Message)
	// shoot has mgem-screenshot take something, as shoot does. A test has its own.
	shoot func(ctx context.Context, what, asker, folder string) (string, error)
	now   func() time.Time

	lock sync.Mutex
	// current is the request that is being worked on, or nil.
	current *request
	// folder has a folder for each picture. It is empty until there is a first one.
	folder string
	// kept are the pictures that a program has been given, the oldest first.
	kept  []kept
	pause pause
	// taken is until when something else is thought to be taken still.
	taken time.Time
	// over is whether this program ends, so that nothing more is begun.
	over bool
}

// request is one that is being worked on.
type request struct {
	handle dbus.ObjectPath
	// chosen is whether the person chooses something for it.
	chosen bool
	// cancel ends it, and ended is closed when nothing is left of it.
	cancel context.CancelFunc
	ended  chan struct{}
}

// kept is a picture that a program has been given.
type kept struct {
	handle dbus.ObjectPath
	folder string
}

func newDesk(send func(*dbus.Message)) *desk {
	return &desk{send: send, shoot: shoot, now: time.Now}
}

// take answers a call, or begins what it asks for, which is answered later.
func (d *desk) take(m *dbus.Message) {
	switch m.Member {
	case "Screenshot":
		options, _ := m.Body[3].(dbus.Dict)
		what, err := wanted(m.Body[1].(string), options)
		d.begin(m, what, err)
	case "PickColor":
		d.begin(m, "colour", nil)
	case "Close":
		d.close(m)
	case "Get":
		value, known := facts[m.Body[1].(string)].(uint32)
		if m.Body[0] != interfaceName || !known {
			d.send(m.Refuse("org.freedesktop.DBus.Error.UnknownProperty", "Unknown property"))
			return
		}
		d.send(m.Reply(variant("u", json.Number(strconv.Itoa(int(value))))))
	case "GetAll":
		if m.Body[0] != interfaceName {
			d.send(m.Reply(dbus.Dict{}))
			return
		}
		d.send(m.Reply(facts))
	}
}

// variant returns a value of this type as an argument that says its type itself.
func variant(kind string, value any) any {
	return argument("v", []any{kind, value})
}

// argument returns a value of a type that Go has no one type for, as dbus.Arguments takes it.
func argument(kind string, value any) any {
	body, err := dbus.Arguments(kind, []any{value})
	if err != nil {
		panic(err) // Only what is written here comes in.
	}
	return body[0]
}

// wanted returns what mgem-screenshot is to take for a program with this ID: "screen" or "window" at
// once, or "part" for what the person chooses.
//
// The portal says permission_store_checked in two cases: when the person has allowed it, and when
// the program wants them to choose, in which case nobody was asked. What is allowed for programs
// without an ID is allowed for all of them together, so the person has not been asked about this one.
func wanted(id string, options dbus.Dict) (string, error) {
	checked, _ := options["permission_store_checked"].(bool)
	interactive, _ := options["interactive"].(bool)
	allowed := checked && !interactive && id != ""
	target, given := options["target"]
	switch {
	case !given || target == targetScreen:
		if allowed {
			return "screen", nil
		}
	case target == targetUsedWindow:
		if allowed {
			return "window", nil
		}
	case target != targetWindow && target != targetArea:
		return "", fmt.Errorf("no such target: %v", target)
	}
	return "part", nil
}

// called returns what a program is called where the person sees it. Its ID tells more than the name
// that it gives itself, but a program outside of a sandbox can choose that too.
func called(id string) string {
	strange := func(r rune) bool {
		return !strings.ContainsRune("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789.-_", r)
	}
	if id == "" || len(id) > 255 || strings.ContainsFunc(id, strange) {
		return "A program"
	}
	return id
}

var (
	errBusy  = errors.New("another request is being worked on")
	errPause = errors.New("the last choice has come to nothing just now")
	errOver  = errors.New("this program ends")
)

// begin starts on a request for what mgem-screenshot calls so, or refuses it.
func (d *desk) begin(m *dbus.Message, what string, err error) {
	d.lock.Lock()
	defer d.lock.Unlock()
	chosen := what == "part" || what == "colour"
	var folder string
	switch {
	case err != nil:
	case d.over:
		err = errOver
	case d.current != nil:
		err = errBusy
	case d.now().Before(d.taken):
		err = errTaken
	case chosen && d.pause.holds(d.now()):
		err = errPause
	default:
		folder, err = d.newFolder()
	}
	if err != nil {
		d.refuse(m, err)
		return
	}
	ctx, cancel := context.WithCancel(context.Background())
	r := &request{handle: m.Body[0].(dbus.ObjectPath), chosen: chosen, cancel: cancel, ended: make(chan struct{})}
	d.current = r
	go func() {
		defer cancel()
		got, err := d.shoot(ctx, what, called(m.Body[1].(string)), folder)
		d.finish(ctx, m, r, folder, got, err)
	}()
}

// refuse tells that a request has failed.
func (d *desk) refuse(m *dbus.Message, err error) {
	fmt.Fprintf(os.Stderr, "%s for %q: %v\n", m.Member, m.Body[1], err)
	d.send(m.Reply(failed, dbus.Dict{}))
}

// finish answers a request with what came of it. What is not for the program is deleted first.
func (d *desk) finish(ctx context.Context, m *dbus.Message, r *request, folder, got string, err error) {
	d.lock.Lock()
	defer d.lock.Unlock()
	// Closed after the picture was there, and before this.
	if ctx.Err() != nil {
		err = ctx.Err()
	}
	isPicture := m.Member == "Screenshot"
	var result dbus.Dict
	if err == nil && isPicture {
		result = dbus.Dict{"uri": (&url.URL{Scheme: "file", Path: got}).String()}
	} else if err == nil {
		result, err = colour(got)
	}
	if err == nil && isPicture {
		d.keep(kept{r.handle, folder})
	} else {
		os.RemoveAll(folder)
	}
	// What was used ends no pause, as a hand may have done it that was busy with something else. What was never shown
	// to the person begins none, but mgem-screenshot is not started over and over for it.
	if errors.Is(err, errTaken) {
		d.taken = d.now().Add(time.Second)
	} else if r.chosen && err != nil {
		d.pause.lengthen(d.now())
	}
	switch {
	case err == nil:
		d.send(m.Reply(done, result))
	case errors.Is(err, errLeft):
		d.send(m.Reply(left, dbus.Dict{}))
	default:
		d.refuse(m, err)
	}
	d.current = nil
	close(r.ended)
}

// colour returns the answer for a colour that is written as #rrggbb.
func colour(written string) (dbus.Dict, error) {
	bits, err := strconv.ParseUint(strings.TrimPrefix(written, "#"), 16, 24)
	if err != nil || len(written) != len("#rrggbb") {
		return nil, fmt.Errorf("no colour: %q", written)
	}
	var parts []any
	for _, shift := range []int{16, 8, 0} {
		part := float64(bits>>shift&0xff) / 0xff
		parts = append(parts, json.Number(strconv.FormatFloat(part, 'g', -1, 64)))
	}
	return dbus.Dict{"color": argument("(ddd)", parts)}, nil
}

// close ends the request with the handle that is called, and answers once nothing is left of it. Where
// the picture is on its way to the program already, it is deleted.
func (d *desk) close(m *dbus.Message) {
	d.lock.Lock()
	defer d.lock.Unlock()
	if r := d.current; r != nil && r.handle == m.Path {
		r.cancel()
		go func() {
			<-r.ended
			d.send(m.Reply())
		}()
		return
	}
	for i := len(d.kept) - 1; i >= 0; i-- {
		if d.kept[i].handle == m.Path {
			os.RemoveAll(d.kept[i].folder)
			d.kept = append(d.kept[:i], d.kept[i+1:]...)
			d.send(m.Reply())
			return
		}
	}
	d.send(m.Refuse("org.freedesktop.DBus.Error.UnknownObject", "No such request"))
}

// drop ends the request that is being worked on, when nobody waits for it any longer.
func (d *desk) drop() {
	d.lock.Lock()
	defer d.lock.Unlock()
	if d.current != nil {
		d.current.cancel()
	}
}

// end ends what is being worked on and deletes all pictures. Nothing is begun after it.
func (d *desk) end() {
	d.drop()
	d.lock.Lock()
	d.over = true
	r := d.current
	d.lock.Unlock()
	if r != nil {
		<-r.ended
	}
	d.lock.Lock()
	defer d.lock.Unlock()
	if d.folder != "" {
		os.RemoveAll(d.folder)
	}
}

// folders is how the folders in $XDG_RUNTIME_DIR begin that have the pictures.
const folders = "mgem-screenshot-portal."

// newFolder makes a folder for one picture.
func (d *desk) newFolder() (string, error) {
	if d.folder == "" {
		runtime := os.Getenv("XDG_RUNTIME_DIR")
		if runtime == "" {
			return "", errors.New("XDG_RUNTIME_DIR is not set")
		}
		// Only one program has the name on the bus, so others were killed or end now.
		others, _ := os.ReadDir(runtime)
		for _, other := range others {
			if strings.HasPrefix(other.Name(), folders) {
				os.RemoveAll(filepath.Join(runtime, other.Name()))
			}
		}
		made, err := os.MkdirTemp(runtime, folders)
		if err != nil {
			return "", err
		}
		d.folder = made
	}
	return os.MkdirTemp(d.folder, "")
}

// keep notes a picture that a program is given, and deletes the oldest where there are too many.
func (d *desk) keep(one kept) {
	d.kept = append(d.kept, one)
	if len(d.kept) > mostKept {
		os.RemoveAll(d.kept[0].folder)
		d.kept = d.kept[1:]
	}
}

// pause keeps programs from asking the person again and again. After each choice that came to
// nothing, however it ended, no other is offered for a time that is four times as long as the last:
// 1 s, 4 s, 16 s and so on, and at most five minutes. Choices that are used in between change nothing.
type pause struct {
	last  time.Duration
	until time.Time
}

const longestPause = 5 * time.Minute

// holds reports whether nothing may be asked now.
func (p *pause) holds(now time.Time) bool { return now.Before(p.until) }

// lengthen begins the next pause. One that ended ten minutes ago or earlier is forgotten.
func (p *pause) lengthen(now time.Time) {
	if now.Sub(p.until) > 2*longestPause {
		p.last = 0
	}
	p.last = min(max(time.Second, 4*p.last), longestPause)
	p.until = now.Add(p.last)
}
