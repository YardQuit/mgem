// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"context"
	"errors"
	"os"
	"path/filepath"
	"reflect"
	"strings"
	"testing"
	"time"

	"mgem/helpers/internal/dbus"
)

const app = "org.a.B"

// shot is what a made-up mgem-screenshot was asked for, and how it is told what comes of it.
type shot struct {
	what, asker, folder string
	ended               chan<- error
}

// made is a desk with a made-up mgem-screenshot, clock and bus.
type made struct {
	*desk
	t     *testing.T
	shots chan shot
	sent  chan *dbus.Message
	clock time.Time
	// deaf is whether mgem-screenshot goes on after it is told to end, as when the picture is there already.
	deaf bool
}

func newMade(t *testing.T) *made {
	t.Setenv("XDG_RUNTIME_DIR", filepath.Join(t.TempDir(), "a b#?ü%"))
	if err := os.Mkdir(os.Getenv("XDG_RUNTIME_DIR"), 0o700); err != nil {
		t.Fatal(err)
	}
	d := &made{t: t, shots: make(chan shot, 1), sent: make(chan *dbus.Message, 20), clock: time.Unix(1e9, 0)}
	d.desk = newDesk(func(m *dbus.Message) { d.sent <- m })
	d.now = func() time.Time { return d.clock }
	d.shoot = func(ctx context.Context, what, asker, folder string) (string, error) {
		ended := make(chan error, 1)
		d.shots <- shot{what, asker, folder, ended}
		select {
		case err := <-ended:
			if err != nil {
				return "", err
			}
		case <-ctx.Done():
			if !d.deaf {
				return "", ctx.Err()
			}
		}
		if what == "colour" {
			return "#3300ff", nil
		}
		path := filepath.Join(folder, "screenshot.png")
		return path, os.WriteFile(path, nil, 0o600)
	}
	return d
}

func asking(member, id string, options dbus.Dict) *dbus.Message {
	return &dbus.Message{Type: dbus.MethodCall, Serial: 1, Sender: ":1.2", Member: member,
		Body: []any{dbus.ObjectPath("/request/1"), id, "", options}}
}

func closing(handle dbus.ObjectPath) *dbus.Message {
	return &dbus.Message{Type: dbus.MethodCall, Serial: 2, Sender: ":1.2", Member: "Close", Path: handle}
}

// next returns the next answer.
func (d *made) next() *dbus.Message {
	d.t.Helper()
	select {
	case m := <-d.sent:
		return m
	case <-time.After(5 * time.Second):
		d.t.Fatal("no answer")
		return nil
	}
}

// answered checks the number in the next answer and returns what comes with it.
func (d *made) answered(want uint32) dbus.Dict {
	d.t.Helper()
	m := d.next()
	if m.Type != dbus.MethodReturn || len(m.Body) != 2 || m.Body[0] != want {
		d.t.Fatalf("got %+v, not %d", m, want)
	}
	return m.Body[1].(dbus.Dict)
}

// ask has a picture chosen, to the end that is given.
func (d *made) ask(end error) {
	d.take(asking("Screenshot", app, dbus.Dict{}))
	(<-d.shots).ended <- end
}

// pictures returns how many folders with pictures there are.
func (d *made) pictures() int {
	found, _ := filepath.Glob(filepath.Join(os.Getenv("XDG_RUNTIME_DIR"), folders+"*", "*"))
	return len(found)
}

// Only a program that the person was asked about, and that did not want them to choose, gets one
// without a choice.
func TestWhoGetsOneWithoutAChoice(t *testing.T) {
	checked := "permission_store_checked"
	for _, one := range []struct {
		id      string
		options dbus.Dict
		want    string
	}{
		{app, dbus.Dict{checked: true}, "screen"},
		{app, dbus.Dict{checked: true, "interactive": false, "target": targetScreen}, "screen"},
		{app, dbus.Dict{checked: true, "target": targetUsedWindow}, "window"},
		{app, dbus.Dict{checked: true, "target": targetWindow}, "part"},
		{app, dbus.Dict{checked: true, "target": targetArea}, "part"},
		// The portal says that it has checked here too, and has asked nobody.
		{app, dbus.Dict{checked: true, "interactive": true}, "part"},
		{app, dbus.Dict{checked: true, "interactive": true, "target": targetScreen}, "part"},
		{app, dbus.Dict{checked: true, "interactive": true, "target": targetUsedWindow}, "part"},
		// It did not know the version, as when this program has just ended.
		{app, dbus.Dict{}, "part"},
		{app, dbus.Dict{"interactive": false}, "part"},
		{app, dbus.Dict{checked: false}, "part"},
		{app, dbus.Dict{checked: "true"}, "part"},
		// That is allowed to all programs without an ID at once.
		{"", dbus.Dict{checked: true}, "part"},
		{app, dbus.Dict{checked: true, "target": uint32(3)}, ""},
		{app, dbus.Dict{checked: true, "target": uint32(0)}, ""},
		{app, dbus.Dict{checked: true, "target": "screen"}, ""},
	} {
		if got, err := wanted(one.id, one.options); got != one.want || (err == nil) != (one.want != "") {
			t.Errorf("%q with %v: %q, %v, not %q", one.id, one.options, got, err, one.want)
		}
	}
}

func TestAPicture(t *testing.T) {
	d := newMade(t)
	d.take(asking("Screenshot", app, dbus.Dict{}))
	got := <-d.shots
	if got.what != "part" || got.asker != app {
		t.Errorf("asked for %+v", got)
	}
	if about, err := os.Stat(got.folder); err != nil || about.Mode().Perm() != 0o700 {
		t.Errorf("the folder is %v, %v", about, err)
	}
	got.ended <- nil
	uri, _ := d.answered(done)["uri"].(string)
	// Nothing of it may be taken for the end of the path.
	if !strings.HasPrefix(uri, "file:///") || !strings.Contains(uri, "/a%20b%23%3F%C3%BC%25/") {
		t.Errorf("the address is %q", uri)
	}
	d.end()
	if left, _ := os.ReadDir(os.Getenv("XDG_RUNTIME_DIR")); len(left) != 0 {
		t.Errorf("%v is left", left)
	}
}

func TestAColour(t *testing.T) {
	d := newMade(t)
	d.take(asking("PickColor", "", dbus.Dict{}))
	got := <-d.shots
	if got.what != "colour" || got.asker != "A program" {
		t.Errorf("asked for %+v", got)
	}
	got.ended <- nil
	if got, want := d.answered(done), (dbus.Dict{"color": argument("(ddd)", []any{number("0.2"), number("0"),
		number("1")})}); !reflect.DeepEqual(got, want) {
		t.Errorf("%v, not %v", got, want)
	}
	if d.pictures() != 0 {
		t.Error("a folder is left of a colour")
	}
	for _, written := range []string{"", "#12345", "#1234567", "1234567", "#12345g", "red"} {
		if got, err := colour(written); err == nil {
			t.Errorf("%q is %v", written, got)
		}
	}
}

func TestOneAtATime(t *testing.T) {
	d := newMade(t)
	d.take(asking("Screenshot", app, dbus.Dict{}))
	first := <-d.shots
	d.take(asking("Screenshot", app, dbus.Dict{}))
	d.answered(failed)
	d.take(asking("PickColor", app, dbus.Dict{}))
	d.answered(failed)
	first.ended <- nil
	if d.answered(done)["uri"] == nil || len(d.shots) != 0 {
		t.Error("the first did not go on")
	}
	d.ask(nil)
	d.answered(done)
}

func TestWhatComesToNothing(t *testing.T) {
	d := newMade(t)
	d.ask(errLeft)
	d.answered(left)
	d.clock = d.clock.Add(time.Hour)
	d.ask(errors.New("it hangs"))
	d.answered(failed)
	if d.pictures() != 0 {
		t.Error("something is left")
	}
}

func TestClose(t *testing.T) {
	d := newMade(t)
	d.take(asking("Screenshot", app, dbus.Dict{}))
	<-d.shots
	d.take(closing("/request/2"))
	if got := d.next(); got.ErrorName != "org.freedesktop.DBus.Error.UnknownObject" {
		t.Errorf("another handle: %+v", got)
	}
	d.take(closing("/request/1"))
	d.answered(failed)
	if got := d.next(); got.Type != dbus.MethodReturn || len(got.Body) != 0 || d.pictures() != 0 {
		t.Errorf("got %+v, and %d pictures", got, d.pictures())
	}
	d.clock, d.deaf = d.clock.Add(time.Hour), true
	d.take(asking("Screenshot", app, dbus.Dict{}))
	<-d.shots
	d.take(closing("/request/1"))
	d.answered(failed)
	if got := d.next(); got.Type != dbus.MethodReturn || d.pictures() != 0 {
		t.Errorf("just taken: %+v, and %d pictures", got, d.pictures())
	}
	// The portal can close one whose answer it has not read yet.
	d.clock = d.clock.Add(time.Hour)
	d.ask(nil)
	d.answered(done)
	d.take(closing("/request/1"))
	if got := d.next(); got.Type != dbus.MethodReturn || d.pictures() != 0 {
		t.Errorf("got %+v, and %d pictures", got, d.pictures())
	}
	d.take(closing("/request/1"))
	if got := d.next(); got.Type != dbus.Error {
		t.Errorf("closed twice: %+v", got)
	}
}

func TestThePortalGoes(t *testing.T) {
	d := newMade(t)
	d.drop()
	d.ask(nil)
	d.answered(done)
	d.take(asking("Screenshot", app, dbus.Dict{}))
	<-d.shots
	d.drop()
	d.answered(failed)
	if d.pictures() != 1 {
		t.Errorf("%d pictures, not the one that a program has", d.pictures())
	}
}

func TestOldPicturesGo(t *testing.T) {
	d := newMade(t)
	old := filepath.Join(os.Getenv("XDG_RUNTIME_DIR"), folders+"old")
	if err := os.MkdirAll(filepath.Join(old, "1"), 0o700); err != nil {
		t.Fatal(err)
	}
	var first string
	for i := range mostKept + 2 {
		d.take(asking("Screenshot", app, dbus.Dict{"permission_store_checked": true}))
		got := <-d.shots
		if i == 0 {
			first = got.folder
		}
		got.ended <- nil
		d.answered(done)
	}
	if _, err := os.Stat(first); err == nil || d.pictures() != mostKept {
		t.Errorf("%d pictures, and the first: %v", d.pictures(), err)
	}
	if _, err := os.Stat(old); err == nil {
		t.Error("what was left by another is there still")
	}
}

// A program that asks all the time gets the person's attention less and less often.
func TestAFlood(t *testing.T) {
	d := newMade(t)
	var choices []int
	began := d.clock
	for d.clock.Sub(began) < 30*time.Minute {
		d.take(asking("Screenshot", app, dbus.Dict{}))
		select {
		case got := <-d.shots:
			choices = append(choices, int(d.clock.Sub(began).Seconds()))
			got.ended <- errLeft
			d.answered(left)
		case m := <-d.sent:
			if m.Body[0] != failed {
				t.Fatalf("got %+v", m)
			}
		}
		d.clock = d.clock.Add(500 * time.Millisecond)
	}
	if want := []int{0, 1, 5, 21, 85, 341, 641, 941, 1241, 1541}; !reflect.DeepEqual(choices, want) {
		t.Errorf("choices after %v seconds, not %v", choices, want)
	}
	// What the person has allowed goes on, and does not end the pause.
	d.take(asking("Screenshot", app, dbus.Dict{"permission_store_checked": true}))
	(<-d.shots).ended <- nil
	d.answered(done)
	d.take(asking("PickColor", app, dbus.Dict{}))
	d.answered(failed)
	// One that is used is followed by the next at once, and changes nothing for when that is left.
	d.clock = d.clock.Add(5 * time.Minute)
	for range 2 {
		d.ask(nil)
		d.answered(done)
	}
	d.ask(errLeft)
	d.answered(left)
	d.clock = d.clock.Add(longestPause - time.Second)
	d.take(asking("PickColor", app, dbus.Dict{}))
	d.answered(failed)
	// It is forgotten in time.
	d.clock = d.clock.Add(time.Hour)
	d.ask(errLeft)
	d.answered(left)
	d.clock = d.clock.Add(time.Second)
	d.ask(nil)
	d.answered(done)
}

// Where something else was being taken the person has seen nothing of it, so the next one may ask after
// a second, however often that was so. Until then mgem-screenshot is not started for anybody.
func TestNotItsTurn(t *testing.T) {
	d := newMade(t)
	for range 3 {
		d.ask(errTaken)
		d.answered(failed)
		d.clock = d.clock.Add(900 * time.Millisecond)
		for _, member := range []string{"Screenshot", "PickColor"} {
			d.take(asking(member, app, dbus.Dict{"permission_store_checked": true}))
			d.answered(failed)
		}
		d.clock = d.clock.Add(100 * time.Millisecond)
	}
	d.ask(nil)
	d.answered(done)
}

// What comes while the program ends is refused, and leaves nothing.
func TestAskedAtTheEnd(t *testing.T) {
	d := newMade(t)
	d.end()
	for _, member := range []string{"Screenshot", "PickColor"} {
		d.take(asking(member, app, dbus.Dict{"permission_store_checked": true}))
		d.answered(failed)
	}
	if left, _ := os.ReadDir(os.Getenv("XDG_RUNTIME_DIR")); len(left) != 0 || len(d.shots) != 0 {
		t.Errorf("%d have begun, and %v is left", len(d.shots), left)
	}
}

func TestWhatAProgramIsCalled(t *testing.T) {
	for id, want := range map[string]string{
		"org.a.B-c_1": "org.a.B-c_1", "": "A program", "a b": "A program", "a\nb": "A program",
		"<b>": "A program", "a\u202eb": "A program", "%1": "A program", strings.Repeat("a", 256): "A program",
	} {
		if got := called(id); got != want {
			t.Errorf("%q is called %q", id, got)
		}
	}
}

func TestTheFacts(t *testing.T) {
	d := newMade(t)
	get := func(member string, arguments ...any) *dbus.Message {
		d.take(&dbus.Message{Type: dbus.MethodCall, Serial: 1, Sender: ":1.2", Member: member, Body: arguments})
		return d.next()
	}
	if got := get("GetAll", interfaceName); !reflect.DeepEqual(got.Body, []any{dbus.Dict{"version": uint32(3),
		"AvailableTargets": uint32(15)}}) {
		t.Errorf("got %+v", got)
	}
	if got := get("Get", interfaceName, "version"); !reflect.DeepEqual(got.Body, []any{variant("u", number("3"))}) {
		t.Errorf("got %+v", got)
	}
	for _, other := range [][]any{{interfaceName, "other"}, {"org.a.B", "version"}} {
		if got := get("Get", other...); got.Type != dbus.Error {
			t.Errorf("%v: %+v", other, got)
		}
	}
}
