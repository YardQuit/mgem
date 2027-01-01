// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"encoding/json"
	"os"
	"slices"
	"strings"
	"syscall"
	"testing"
	"time"

	"mgem/helpers/internal/dbus"
	"mgem/helpers/internal/permissions"
	"mgem/helpers/internal/portal"
	"mgem/helpers/internal/sharing"
)

const ticked = `{"answer": "share", "screen": "DP-1", "again": true}`

// keepsFor is the store of the portal, with an entry for each of these programs. It returns what gives those that are
// left.
func (w *world) keepsFor(ids ...string) func() []string {
	w.t.Helper()
	store := own(w.t, permissions.Name)
	go func() {
		for {
			m, err := store.Read()
			if err != nil {
				return
			}
			switch m.Member {
			case "List":
				store.Send(m.Reply([]string{"one", "two"}))
			case "DeletePermission":
				w.lock.Lock()
				ids = slices.DeleteFunc(ids, func(id string) bool {
					return slices.Equal(m.Body, []any{"screencast", "two", id})
				})
				w.lock.Unlock()
				store.Send(m.Refuse("org.freedesktop.portal.Error.NotFound", "nothing"))
			}
		}
	}()
	return func() []string {
		w.lock.Lock()
		defer w.lock.Unlock()
		return slices.Clone(ids)
	}
}

// settles answers the question that the portal was asked or is asked next, which tells that it has written all.
func (w *world) settles() {
	w.t.Helper()
	late := time.AfterFunc(5*time.Second, func() { w.front.Close() })
	defer late.Stop()
	for w.settling == nil {
		m, err := w.front.Read()
		if err != nil {
			w.t.Fatal("the portal is not asked: ", err)
		}
		if m.Type == dbus.MethodCall {
			w.settling = m
		}
	}
	w.front.Send(w.settling.Reply(portal.Argument("v", []any{"u", json.Number("6")})))
	w.settling = nil
}

// A program that the person has stopped asks the next time, whatever it brings, until they allow it again.
func TestWhoWasStoppedAsks(t *testing.T) {
	for name, stop := range map[string]func(w *world){
		"in the bar":  func(w *world) { w.press("stop 1") },
		"all of them": func(w *world) { w.press("stop") },
		"by the lock": func(w *world) {
			if err := run([]string{"end"}); err != nil {
				w.t.Error(err)
			}
		},
		"its leave is taken": func(w *world) {
			go sharing.Ask(5*time.Second, sharing.EndOf, app)
		},
	} {
		t.Run(name, func(t *testing.T) {
			w := newWorld(t)
			left := w.keepsFor(app, "org.a.C")
			w.begin(app, persists(keptDP1)).unasked()
			w.bar(1)
			waits := w.prepare(app, persists(keptDP1))
			stop(w)
			w.bar(0)
			w.settles()
			if name != "its leave is taken" {
				for range 100 {
					if len(left()) == 1 {
						break
					}
					time.Sleep(20 * time.Millisecond)
				}
				if got := left(); !slices.Equal(got, []string{"org.a.C"}) {
					t.Errorf("the portal keeps something for %q", got)
				}
			}
			if name == "in the bar" || name == "all of them" {
				waits.start()
				if got := waits.asks(theScreen); !strings.HasPrefix(got, "[0,") {
					t.Errorf("one that was waiting: %s", got)
				}
				waits.ends()
			}
			x := w.begin(app, persists(keptDP1))
			if got := x.asks(theScreen); !strings.HasPrefix(got, "[0,") || strings.Contains(got, "restore_data") {
				t.Errorf("got %s", got)
			}
			x.ends()
			// A yes without the tick is for once.
			x = w.begin(app, persists(keptDP1))
			if got := x.asks(ticked); !strings.Contains(got, "restore_data") {
				t.Errorf("got %s", got)
			}
			x.ends()
			w.begin(app, persists(keptDP1)).unasked()
		})
	}
}

// A leave that is given while another sharing of the program begins to end does not outlive the stop that came after it.
func TestStoppedAfterTheTick(t *testing.T) {
	w := newWorld(t)
	w.shares(app, theScreen)
	w.bar(1)
	begins, goOn := make(chan bool, 1), make(chan bool)
	w.hyprlandsPortal(func() { w.before["Start"] = func() { begins <- true; <-goOn } })
	x := w.begin(app, persists(""))
	w.question()
	w.put("answer", ticked+"\n")
	<-begins
	w.press("stop 1")
	w.bar(0)
	w.hyprlandsPortal(func() { delete(w.before, "Start") })
	close(goOn)
	if got := x.answered(); !strings.HasPrefix(got, "[0,") || strings.Contains(got, "restore_data") {
		t.Errorf("got %s", got)
	}
	x = w.begin(app, persists(keptDP1))
	if got := x.asks(ticked); !strings.Contains(got, "restore_data") {
		t.Errorf("one after it: %s", got)
	}
}

// What is given anew before the portal has written the old stays in its store.
func TestALeaveGivenAnewStays(t *testing.T) {
	w := newWorld(t)
	left := w.keepsFor(app, "org.a.C")
	w.shares(app, theScreen)
	w.shares("org.a.C", theWindow)
	w.bar(2)
	w.press("stop")
	w.bar(0)
	if got := w.begin(app, persists("")).asks(ticked); !strings.Contains(got, "restore_data") {
		t.Errorf("got %s", got)
	}
	w.settles()
	for range 100 {
		if !slices.Contains(left(), "org.a.C") {
			break
		}
		time.Sleep(20 * time.Millisecond)
	}
	time.Sleep(200 * time.Millisecond)
	if got := left(); !slices.Equal(got, []string{app}) {
		t.Errorf("the portal keeps something for %q", got)
	}
}

// What ends otherwise leaves what was allowed as it is, and so does the end of what another program shares.
func TestWhoWasNotStoppedDoesNotAsk(t *testing.T) {
	w := newWorld(t)
	w.begin(app, persists(keptDP1)).unasked()
	w.shares("org.a.C", theWindow)
	list := w.bar(2)
	w.press("stop " + string('0'+rune(list[1].Number)))
	w.bar(1)
	w.events.Write([]byte("monitorremoved>>DP-1\n"))
	w.bar(0)
	w.begin(app, persists(keptDP1)).unasked()
}

// One that begins with a leave, while the person stops another of the same program, does not go on.
func TestStoppedWhileItBegins(t *testing.T) {
	w := newWorld(t)
	first := w.shares(app, theScreen)
	w.bar(1)
	begins := make(chan bool, 1)
	goOn := make(chan bool)
	w.hyprlandsPortal(func() { w.before["Start"] = func() { begins <- true; <-goOn } })
	x := w.begin(app, persists(keptDP1))
	<-begins
	w.press("stop")
	w.bar(0)
	w.hyprlandsPortal(func() { delete(w.before, "Start") })
	close(goOn)
	if got := x.answered(); got != "refused" {
		t.Errorf("got %s", got)
	}
	w.closed(first, x)
}

// What is taken back ends also where nothing is shared with it yet: it is not in the store then.
func TestALeaveThatWaits(t *testing.T) {
	w := newWorld(t)
	x, other := w.prepare(app, persists(keptDP1)), w.prepare("org.a.C", persists(keptDP1))
	go sharing.Ask(5*time.Second, sharing.EndOf, app)
	w.settles()
	w.gone = []string{string(x.session)} // settles has read past that.
	x.start()
	if got := x.answered(); got != "refused" {
		t.Errorf("got %s", got)
	}
	other.start()
	other.unasked()
	w.hyprlandsPortal(func() { w.silent = []string{"Start"} })
	begins := w.begin("org.a.D", persists(keptDP1))
	for range 100 {
		if calls, _ := w.asked(); strings.Contains(calls, "Start "+string(begins.session)) {
			break
		}
		time.Sleep(20 * time.Millisecond)
	}
	go sharing.Ask(5*time.Second, sharing.EndOf, "org.a.D")
	if got := begins.answered(); got != "refused" {
		t.Errorf("one that begins: %s", got)
	}
}

// What was handed over a while ago does not count, as the Permissions page does not show it.
func TestAnOldLeave(t *testing.T) {
	shorten(t, func(l *limits) { l.fresh = 50 * time.Millisecond })
	w := newWorld(t)
	x := w.prepare(app, persists(keptDP1))
	time.Sleep(100 * time.Millisecond)
	x.start()
	x.asks(theScreen)
}

// Each of these brings something that is no leave for what it wants.
func TestWhatIsNoLeave(t *testing.T) {
	change := func(name string, value any) map[string]any {
		all := persists(keptDP1)
		all[name] = value
		return all
	}
	kept := func(who, version string) map[string]any {
		return change("restore_data", []any{"(suv)", []any{who, json.Number(version), []any{"s", keptDP1}}})
	}
	for name, options := range map[string]map[string]any{
		"of another part":                   kept("hyprland", "1"),
		"of another version":                kept(keeper, "2"),
		"for windows alone":                 change("types", []any{"u", json.Number("2")}),
		"until the program ends":            change("persist_mode", []any{"u", json.Number("1")}),
		"of one that wants none any longer": change("persist_mode", []any{"u", json.Number("0")}),
	} {
		t.Run(name, func(t *testing.T) {
			w := newWorld(t)
			x := w.begin(app, options)
			if offered := w.question().Again; offered != (options["persist_mode"].([]any)[1] == json.Number("2")) {
				t.Errorf("the box is there: %v", offered)
			}
			x.asks(theWindow)
		})
	}
}

// Who answers the question with the box ticked that was not there gives no leave.
func TestATickWithoutTheBox(t *testing.T) {
	w := newWorld(t)
	x := w.begin(app, options(3, "persist_mode", []any{"u", json.Number("1")}))
	if got := x.asks(ticked); !strings.HasPrefix(got, "[0,") || strings.Contains(got, "persist_mode") {
		t.Errorf("got %s", got)
	}
}

// Nothing is shared any longer when the portal ends, or when MGEM's part is told to.
func TestWhoAsksHasEnded(t *testing.T) {
	t.Run("the portal", func(t *testing.T) {
		w := newWorld(t)
		x := w.shares(app, theScreen)
		w.bar(1)
		w.front.Close()
		w.bar(0)
		w.closed(x)
	})
	t.Run("the part", func(t *testing.T) {
		w := newWorld(t)
		x := w.shares(app, theScreen)
		// It has taken the signal for itself by now.
		if err := syscall.Kill(os.Getpid(), syscall.SIGTERM); err != nil {
			t.Fatal(err)
		}
		if err := <-w.ended; err != nil {
			t.Error(err)
		}
		w.ended <- nil
		if calls, _ := w.asked(); !strings.Contains(calls, "Close "+string(x.session)) {
			t.Errorf("it is shared still: %s", calls)
		}
	})
}
