// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"context"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"testing"
	"time"

	"mgem/helpers/internal/dbus"
)

// window is one that is open, and how it is told what the person does.
type window struct {
	wish  wish
	ended chan<- answer
}

// made is a desk with made-up windows and a made-up portal.
type made struct {
	*desk
	*maker
	windows chan window
	sent    chan *dbus.Message
}

func newMade(t *testing.T) *made {
	t.Setenv("XDG_STATE_HOME", t.TempDir())
	d := &made{maker: newMaker(t), windows: make(chan window, 20), sent: make(chan *dbus.Message, 20)}
	d.desk = newDesk(func(m *dbus.Message) { d.sent <- m })
	d.desk.ask = func(ctx context.Context, w wish, a *answer) error {
		ended := make(chan answer, 1)
		d.windows <- window{w, ended}
		select {
		case *a = <-ended:
			if a.End == "" {
				return errors.New("it was killed")
			}
			return nil
		case <-ctx.Done():
			return ctx.Err()
		}
	}
	return d
}

// open has a request with this number come from a program, and returns its window.
func (d *made) open(number int, id string, options map[string]option) window {
	d.t.Helper()
	d.take(d.call("OpenFile", number, id, options))
	select {
	case w := <-d.windows:
		return w
	case m := <-d.sent:
		d.t.Fatalf("it was answered: %+v", m)
	case <-time.After(5 * time.Second):
		d.t.Fatal("there is no window")
	}
	return window{}
}

// answered checks the number in the next answer.
func (d *made) answered(what string, want uint32) {
	d.t.Helper()
	select {
	case m := <-d.sent:
		if m.Type != dbus.MethodReturn || len(m.Body) != 2 || m.Body[0] != want {
			d.t.Errorf("%s: %+v, not %d", what, m, want)
		} else if given := m.Body[1].(dbus.Dict); (len(given) > 0) != (want == chosen) {
			d.t.Errorf("%s: %v with %d", what, given, want)
		}
	case <-time.After(5 * time.Second):
		d.t.Errorf("%s: no answer", what)
	}
}

// none waits until no window is open.
func (d *made) none() {
	d.t.Helper()
	for range 100 {
		d.lock.Lock()
		left := len(d.desk.open)
		d.lock.Unlock()
		if left == 0 {
			return
		}
		time.Sleep(10 * time.Millisecond)
	}
	d.t.Error("requests are left")
}

func TestHowAWindowEnds(t *testing.T) {
	d := newMade(t)
	one := []string{"file:///a"}
	for _, end := range []struct {
		answer answer
		want   uint32
	}{
		{answer{End: "chosen", URIs: one, Reals: one, Type: -1}, chosen},
		{answer{End: "left", URIs: one, Reals: one, Type: -1}, left},
		{answer{End: "locked"}, failed}, {answer{End: "odd", URIs: one, Reals: one, Type: -1}, failed},
		{answer{End: "chosen", Type: -1}, failed}, {answer{}, failed},
	} {
		d.open(1, app, nil).ended <- end.answer
		d.answered(fmt.Sprintf("%+v", end.answer), end.want)
		d.none()
	}
}

func TestClose(t *testing.T) {
	d := newMade(t)
	d.open(1, app, nil)
	other := d.open(2, app, nil)
	closing := &dbus.Message{Type: dbus.MethodCall, Serial: 2, Sender: ":1.2", Member: "Close", Path: "/request/1"}
	d.take(closing)
	d.answered("the one that is closed", failed)
	if m := <-d.sent; m.Type != dbus.MethodReturn || len(m.Body) != 0 {
		t.Errorf("Close: %+v", m)
	}
	d.take(closing)
	if m := <-d.sent; m.Type != dbus.Error {
		t.Errorf("a second Close: %+v", m)
	}
	other.ended <- answer{End: "left"}
	d.answered("the other", left)
}

func TestHowManyWindows(t *testing.T) {
	d := newMade(t)
	refused := func(what string, number int, id string) {
		t.Helper()
		d.take(d.call("OpenFile", number, id, nil))
		d.answered(what, failed)
	}
	first := d.open(0, app, nil)
	refused("the same handle", 0, "org.a.C")
	for number := 1; number < mostOfOne; number++ {
		d.open(number, app, nil)
	}
	refused("one more of a program", 100, app)
	for number := mostOfOne; number < mostWindows; number++ {
		d.open(number, "", nil)
	}
	refused("one more of all", 100, "org.a.D")
	first.ended <- answer{End: "left"}
	d.answered("the first", left)
	for range 100 {
		d.lock.Lock()
		open := len(d.desk.open)
		d.lock.Unlock()
		if open < mostWindows {
			break
		}
		time.Sleep(10 * time.Millisecond)
	}
	d.open(100, "org.a.D", nil)
}

// Reading what one program asks for can take long, and meanwhile others get their windows. It counts as open all the same.
func TestARequestThatIsSlowToRead(t *testing.T) {
	d := newMade(t)
	usual, goOn := known, make(chan struct{})
	known = func() kinds { <-goOn; return kinds{} }
	t.Cleanup(func() { known = usual })
	var calls []*dbus.Message
	for number := range mostOfOne + 1 {
		calls = append(calls, d.call("OpenFile", number, app, map[string]option{"filters": {"a(sa(us))", `[["A",[[1,"a/b"]]]]`}}))
	}
	calls = append(calls, d.call("OpenFile", 10, "org.a.C", nil))
	taken := make(chan struct{})
	go func() {
		for _, m := range calls {
			d.take(m)
		}
		close(taken)
	}()
	select {
	case <-taken:
	case <-time.After(5 * time.Second):
		close(goOn)
		t.Fatal("the next calls wait")
	}
	d.answered("one more than there can be", failed)
	if w := <-d.windows; w.wish.Asker != "org.a.C" {
		t.Errorf("the first window is for %s", w.wish.Asker)
	}
	close(goOn)
	for range mostOfOne {
		<-d.windows
	}
}

func TestARequestThatIsTakenBackAsItIsAnswered(t *testing.T) {
	d := newMade(t)
	d.desk.ask = func(ctx context.Context, w wish, a *answer) error {
		d.windows <- window{wish: w}
		<-ctx.Done()
		*a = answer{End: "chosen", URIs: []string{"file:///a"}, Reals: []string{"file:///a"}, Type: -1}
		return nil
	}
	d.open(1, app, nil)
	d.drop()
	d.answered("chosen too late", failed)
}

func TestTheEnd(t *testing.T) {
	d := newMade(t)
	d.open(1, app, nil)
	d.open(2, app, nil)
	d.drop()
	d.answered("without the portal", failed)
	d.answered("without the portal", failed)
	d.none()
	d.open(3, app, nil)
	d.end()
	d.answered("at the end", failed)
	d.take(d.call("OpenFile", 4, app, nil))
	d.answered("after the end", failed)
	if len(d.windows) != 0 {
		t.Error("a window was opened after the end")
	}
}

func TestWhereItBegins(t *testing.T) {
	d := newMade(t)
	folder, other := t.TempDir(), t.TempDir()
	begins := func(what, id, wanted, want string, size int) {
		t.Helper()
		options := map[string]option{}
		if wanted != "" {
			options["current_folder"] = bytes(wanted)
		}
		w := d.open(1, id, options)
		if w.wish.Folder != want || len(w.wish.Size) != size {
			t.Errorf("%s: %q and %v, not %q", what, w.wish.Folder, w.wish.Size, want)
		}
		w.ended <- answer{End: "left"}
		d.answered(what, left)
		d.none()
	}
	begins("the first time", app, "", "", 0)
	d.open(1, app, nil).ended <- answer{End: "chosen", URIs: []string{"file:///a"}, Reals: []string{"file:///a"}, Type: -1,
		Folder: folder, Size: []int{500, 400}}
	d.answered("a file", chosen)
	d.none()
	begins("the next", app, "", folder, 2)
	begins("another program", "org.a.C", "", "", 0)
	begins("where the program wants", app, other, other, 2)
	begins("where there is nothing", app, "/nowhere", folder, 2)
	t.Chdir(other)
	odd := filepath.Join(other, "a\xff")
	for _, one := range []string{odd, filepath.Join(other, "a")} {
		if err := os.Mkdir(one, 0o700); err != nil {
			t.Fatal(err)
		}
	}
	begins("a path that is not from the top", app, "a", folder, 2)
	begins("one that is no text", app, odd, folder, 2)
	if err := os.Remove(folder); err != nil {
		t.Fatal(err)
	}
	begins("when it is gone", app, "", "", 2)
}

func TestPlacesThatAreKept(t *testing.T) {
	path := filepath.Join(t.TempDir(), "new", "places.json")
	p := &places{path: path}
	for number := range mostPlaces + 5 {
		p.keep(fmt.Sprint(number), answer{Folder: "/a"})
	}
	kept := p.read()
	if _, ok := kept["4"]; ok || len(kept) != mostPlaces || kept["5"].Folder != "/a" {
		t.Errorf("%d are kept", len(kept))
	}
	if about, err := os.Stat(path); err != nil || about.Mode().Perm() != 0o600 {
		t.Errorf("%v, %v", about, err)
	}
	for _, broken := range []string{"{broken", "null", "[]", ""} {
		if err := os.WriteFile(path, []byte(broken), 0o600); err != nil {
			t.Fatal(err)
		}
		if got := p.read(); len(got) != 0 {
			t.Errorf("%q: %v", broken, got)
		}
		p.keep("a", answer{Folder: "/b"})
		if got := p.read(); got["a"].Folder != "/b" {
			t.Errorf("after %q: %v", broken, got)
		}
	}
}

// Each look at a drive that does not answer holds a thread, so there is an end to them.
func TestDrivesThatDoNotAnswer(t *testing.T) {
	for range mostLooks {
		looks <- struct{}{}
	}
	if !isFolder("/nowhere") {
		t.Error("one more look was taken")
	}
	for range mostLooks {
		<-looks
	}
	if isFolder("/nowhere") {
		t.Error("nothing is looked at any longer")
	}
}
