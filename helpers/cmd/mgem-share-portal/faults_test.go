// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"encoding/json"
	"fmt"
	"net"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"mgem/helpers/internal/dbus"
	"mgem/helpers/internal/portal"
)

// logind makes one with two sessions of the person, of which the other one came first and is what it calls "auto". front
// says of MGEM's own whether it is in front, or is the name of an error where it has none, or nil for no answer at all.
func (w *world) logind(front any) {
	w.t.Helper()
	bus := own(w.t, "org.freedesktop.login1")
	w.t.Setenv("DBUS_SYSTEM_BUS_ADDRESS", os.Getenv("DBUS_SESSION_BUS_ADDRESS"))
	answer := func(m *dbus.Message) *dbus.Message {
		refusal, none := front.(string)
		switch {
		case front == nil:
			return nil
		case m.Member == "GetSessionByPID" && none:
			return m.Refuse(refusal, "no")
		// The made-up Hyprland is in the process of the test.
		case m.Member == "GetSessionByPID" && m.Body[0] == uint32(os.Getpid()):
			return m.Reply(dbus.ObjectPath("/org/freedesktop/login1/session/_37"))
		case m.Member == "Get" && m.Body[1] == "Active" && m.Path == "/org/freedesktop/login1/session/_37":
			return m.Reply(portal.Argument("v", []any{"b", front}))
		case m.Member == "Get" && m.Body[1] == "Active" && !none:
			return m.Reply(portal.Argument("v", []any{"b", !front.(bool)}))
		}
		return m.Refuse("org.freedesktop.DBus.Error.UnknownObject", "no")
	}
	go func() {
		for {
			m, err := bus.Read()
			if err != nil {
				return
			}
			if m.Type != dbus.MethodCall {
				continue
			}
			if reply := answer(m); reply != nil {
				bus.Send(reply)
			}
		}
	}()
}

// The person who is at the computer can share, also with another desktop of theirs behind, and so can one where no logind
// knows of sessions.
func TestWhoIsAtTheComputer(t *testing.T) {
	for name, login := range map[string]func(w *world){
		"this one":   func(w *world) { w.logind(true) },
		"no logind":  func(w *world) { w.t.Setenv("DBUS_SYSTEM_BUS_ADDRESS", os.Getenv("DBUS_SESSION_BUS_ADDRESS")) },
		"no session": func(w *world) { w.logind("org.freedesktop.login1.NoSessionForPID") },
	} {
		t.Run(name, func(t *testing.T) {
			w := newWorld(t)
			login(w)
			w.shares(app, theScreen)
		})
	}
}

// Who may wait for the question is told that there is none, and who has another session in front is not.
func TestWhoIsToldOfNoQuestion(t *testing.T) {
	const text = "Sharing did not begin: " + app + ": The computer does not say who uses it just now, as systemd-logind does not answer."
	for name, one := range map[string]struct {
		own    any
		kept   string
		notice string
	}{
		"silent":               {nil, "", text},
		"silent, with a leave": {nil, keptDP1, text},
		"an odd answer":        {"org.a.Error", "", text},
		"away":                 {false, "", "none"},
		"away, with a leave":   {false, keptDP1, "none"},
	} {
		t.Run(strings.ReplaceAll(name, ",", ""), func(t *testing.T) {
			w := newWorld(t)
			notice := w.notices()
			w.logind(one.own)
			if got := w.begin(app, persists(one.kept)).answered(); got != "refused" {
				t.Errorf("got %s", got)
			}
			if got := notice(); got != one.notice {
				t.Errorf("the notice is %q", got)
			}
			if one.notice != "none" {
				if got := notice(); got != "none" {
					t.Errorf("and another: %q", got)
				}
			}
		})
	}
	t.Run("after Share", func(t *testing.T) {
		w := newWorld(t)
		notice := w.notices()
		x := w.begin(app, options(3))
		w.question()
		w.logind(nil)
		if got := x.asks(theScreen); got != "refused" {
			t.Errorf("got %s", got)
		}
		if got := notice(); got != text {
			t.Errorf("the notice is %q", got)
		}
	})
}

// notices is a made-up list of notices. It returns what waits for the next one and gives its text.
func (w *world) notices() func() string {
	w.t.Helper()
	bus, told := own(w.t, "org.freedesktop.Notifications"), make(chan string, 9)
	go func() {
		for {
			m, err := bus.Read()
			if err != nil {
				return
			}
			if m.Member == "Notify" {
				bus.Send(m.Reply(uint32(1)))
				told <- fmt.Sprint(m.Body[3], ": ", m.Body[4])
			}
		}
	}()
	return func() string {
		select {
		case text := <-told:
			return text
		case <-time.After(3 * time.Second):
			return "none"
		}
	}
}

// What the person has chosen is shared or nothing is, when another window or screen has its name by then. They are
// told.
func TestAnotherUnderTheSameName(t *testing.T) {
	part := `{"answer": "share", "screen": "DP-1", "part": [15, 30, 301, 300]}`
	windows := func(old, new string) func(*world) {
		return func(w *world) { w.put("windows", strings.Replace(madeWindows, old, new, 1)) }
	}
	screens := func(old, new string) func(*world) {
		return func(w *world) { w.put("screens", strings.Replace(madeScreens, old, new, 1)) }
	}
	for name, one := range map[string]struct {
		answer string
		change func(*world)
		shared bool
	}{
		"another window":             {theWindow, windows("18000001", "18000009"), false},
		"a window that is hidden":    {theWindow, windows(`"one[HA>]", "mapped": true`, `"one[HA>]", "mapped": false`), false},
		"a window with a new title":  {theWindow, windows("one[HA>]", "other"), true},
		"another screen":             {theScreen, screens(`"serial": "7"`, `"serial": "8"`), false},
		"another model":              {theScreen, screens("U2723", "U2724"), false},
		"another make":               {theScreen, screens("Dell", "Other"), false},
		"a screen that is off":       {theScreen, screens(`"disabled": false`, `"disabled": true`), false},
		"a screen with a new scale":  {theScreen, screens("1.5", "2"), true},
		"a part of another":          {part, screens(`"serial": "7"`, `"serial": "8"`), false},
		"a part with a new scale":    {part, screens("1.5", "2"), false},
		"a part of one that turned":  {part, screens(`"transform": 0`, `"transform": 2`), false},
		"a part of one that moved":   {part, screens(`"width"`, `"x": 100, "width"`), false},
		"a part while another turns": {part, screens(`"transform": 1`, `"transform": 2`), true},
	} {
		for _, late := range []bool{false, true} {
			t.Run(name+map[bool]string{true: " late"}[late], func(t *testing.T) {
				w := newWorld(t)
				notice := w.notices()
				x := w.begin(app, options(3))
				w.question()
				if late {
					w.hyprlandsPortal(func() { w.before["Start"] = func() { one.change(w) } })
				} else {
					one.change(w)
				}
				w.put("answer", one.answer+"\n")
				if got := x.answered(); strings.HasPrefix(got, "[0,") != one.shared {
					t.Fatalf("got %s", got)
				}
				calls, _ := w.asked()
				if one.shared {
					return
				}
				if !late && calls != "" {
					t.Errorf("Hyprland's portal was asked %s", calls)
				}
				if late {
					w.closed(x)
				}
				if got := notice(); got != "Sharing did not begin: "+app+": What was chosen is not there any longer, or has changed." {
					t.Errorf("the notice is %q", got)
				}
			})
		}
	}
}

// What cannot be told from the next one, or is not on a screen, is not offered.
func TestWhatIsNotOffered(t *testing.T) {
	w := newWorld(t)
	w.put("windows", strings.Replace(strings.Replace(madeWindows, `"stableId": "18000001", `, "", 1),
		`"title": "", "mapped": true`, `"title": "", "mapped": false`, 1))
	w.put("screens", strings.Replace(madeScreens, `"disabled": false}]`, `"disabled": true}]`, 1))
	x := w.begin(app, options(3))
	if q := w.question(); len(q.Windows) != 0 || len(q.Screens) != 1 || q.Screens[0].Name != "DP-1" {
		t.Errorf("asked %+v", q)
	}
	if got := x.asks(theWindow); got != "refused" {
		t.Errorf("got %s", got)
	}
}

// Another program than MGEM's can be what Hyprland's portal asks. Then nothing is shared, and the person is told.
func TestAnotherPicker(t *testing.T) {
	for name, one := range map[string]struct {
		id     string
		wants  map[string]any
		answer string
		change func(w *world)
	}{
		"it has not asked":      {app, options(3), theScreen, func(w *world) { w.other, w.kind = true, "1" }},
		"with a leave":          {app, persists(keptDP1), "", func(w *world) { w.other, w.kind = true, "1" }},
		"a window for a screen": {app, options(3), theScreen, func(w *world) { w.kind = "2" }},
		"a screen for a window": {app, options(3), theWindow, func(w *world) { w.kind = "1" }},
	} {
		t.Run(name, func(t *testing.T) {
			w := newWorld(t)
			notice := w.notices()
			w.hyprlandsPortal(func() { one.change(w) })
			x := w.begin(one.id, one.wants)
			if one.answer != "" {
				w.question()
				w.put("answer", one.answer+"\n")
			}
			if got := x.answered(); got != "refused" {
				t.Errorf("got %s", got)
			}
			w.closed(x)
			if calls, _ := w.asked(); one.answer != theWindow && name != "a window for a screen" && strings.Contains(calls, "Start") {
				t.Errorf("asked %s", calls)
			}
			if got := notice(); !strings.HasPrefix(got, "Sharing did not begin: "+app+": Hyprland's part") {
				t.Errorf("the notice is %q", got)
			}
			w.hyprlandsPortal(func() { w.other, w.kind = false, "" })
			w.shares("org.a.C", theScreen)
		})
	}
}

// Two that begin at the same time get each its own.
func TestTwoAtOnce(t *testing.T) {
	w := newWorld(t)
	w.hyprlandsPortal(func() { w.before["CreateSession"] = func() { time.Sleep(200 * time.Millisecond) } })
	one := w.begin(app, persists(keptDP1))
	other := w.begin("org.a.C", persists(`{"name":"DP-2","make":"X","model":"","serial":""}`))
	one.unasked()
	other.unasked()
	calls, picked := w.asked()
	first := strings.Index(calls, "SelectSources "+string(one.session))
	second := strings.Index(calls, "SelectSources "+string(other.session))
	want := "[SELECTION]/screen:DP-1, [SELECTION]/screen:DP-2"
	if second < first {
		want = "[SELECTION]/screen:DP-2, [SELECTION]/screen:DP-1"
	}
	if picked != want {
		t.Errorf("chosen were %s, for %s", picked, calls)
	}
}

// One that is ended while it begins is not shared, and nobody is told that it is.
func TestEndedWhileItBegins(t *testing.T) {
	w := newWorld(t)
	x := w.prepare(app, persists(keptDP1))
	w.hyprlandsPortal(func() {
		w.before["Start"] = func() {
			w.call(x.session, portal.SessionInterface, "Close")
			time.Sleep(100 * time.Millisecond)
		}
	})
	x.start()
	if got := x.answered(); got != "refused" {
		t.Errorf("got %s", got)
	}
	w.closed(x)
	select {
	case list := <-w.lists:
		t.Errorf("the bar was told of %+v", list)
	case <-time.After(300 * time.Millisecond):
	}
}

// slowly has hyprctl take its time.
func (w *world) slowly() {
	w.put("hyprctl.slow", strings.Replace(hyprctl, "case", "sleep 0.3\ncase", 1))
	if err := os.Chmod(filepath.Join(w.folder, "hyprctl.slow"), 0o755); err != nil {
		w.t.Fatal(err)
	}
	if err := os.Rename(filepath.Join(w.folder, "hyprctl.slow"), filepath.Join(w.folder, "hyprctl")); err != nil {
		w.t.Fatal(err)
	}
}

// Nor is one that ends during the last look, when Hyprland's portal shares already.
func TestEndedDuringTheLastLook(t *testing.T) {
	w := newWorld(t)
	w.hyprlandsPortal(func() { w.before["Start"] = w.slowly })
	x := w.begin(app, persists(keptDP1))
	w.bar(1)
	time.Sleep(100 * time.Millisecond)
	w.call(x.session, portal.SessionInterface, "Close")
	if got := x.answered(); got != "refused" {
		t.Errorf("got %s", got)
	}
	w.closed(x)
}

// A question stays for so long, and Hyprland's portal is waited for so long.
func TestHowLongItWaits(t *testing.T) {
	shorten(t, func(l *limits) { l.patience, l.beginning = 300*time.Millisecond, 300*time.Millisecond })
	t.Run("for an answer", func(t *testing.T) {
		w := newWorld(t)
		x := w.begin(app, options(3))
		w.question()
		if got := x.answered(); got != "refused" {
			t.Errorf("got %s", got)
		}
	})
	for _, member := range []string{"CreateSession", "SelectSources", "Start"} {
		t.Run("for "+member, func(t *testing.T) {
			w := newWorld(t)
			w.hyprlandsPortal(func() { w.silent = []string{member} })
			x := w.begin(app, persists(keptDP1))
			if got := x.answered(); got != "refused" {
				t.Errorf("got %s", got)
			}
			w.closed(x)
		})
	}
}

// A menu bar that does not read holds up nothing for long.
func TestABarThatHangs(t *testing.T) {
	here, there := net.Pipe()
	defer there.Close()
	b := newBar(func(int) {})
	b.list = []entry{{Number: 1}}
	served := make(chan bool)
	go func() { b.serve(here); close(served) }()
	select {
	case <-served:
	case <-time.After(5 * time.Second):
		t.Error("it waits still")
	}
}

// What comes out of its turn is refused and changes nothing.
func TestTheOrderOfTheCalls(t *testing.T) {
	w := newWorld(t)
	x := w.begin(app, options(3))
	w.question()
	choose := func(path dbus.ObjectPath) string {
		return w.replied(w.call(portal.Path, interfaceName, "SelectSources", x.handle, path, app, dbus.Dict{}))
	}
	start := func(path dbus.ObjectPath) string {
		return w.replied(w.call(portal.Path, interfaceName, "Start", dbus.ObjectPath("/request/1_1/other"), path, app, "",
			dbus.Dict{}))
	}
	if got := choose(x.session); got != "refused" {
		t.Errorf("SelectSources after Start: %s", got)
	}
	if got := start(x.session); got != "refused" {
		t.Errorf("Start twice: %s", got)
	}
	if one, other := choose("/session/1_1/none"), start("/session/1_1/none"); one != "refused" || other != "refused" {
		t.Errorf("without a session: %s, %s", one, other)
	}
	if got := x.asks(theScreen); !strings.HasPrefix(got, "[0,") {
		t.Errorf("the first one: %s", got)
	}
}

// A request that is taken back while the part still looks whether anything may be shared has no question. It is
// answered at once, also while another question is there.
func TestTakenBackBeforeTheQuestion(t *testing.T) {
	w := newWorld(t)
	first := w.begin("org.a.C", options(3))
	w.question()
	w.slowly()
	x := w.begin(app, options(3))
	time.Sleep(100 * time.Millisecond)
	w.call(x.handle, "org.freedesktop.impl.portal.Request", "Close")
	if got := x.answered(); got != "refused" {
		t.Errorf("got %s", got)
	}
	if q := w.question(); q.Asker != first.id {
		t.Errorf("the question is that of %s", q.Asker)
	}
}

// The questions that wait are refused at the lock, and not one after the other once it is open.
func TestTheLockDropsTheQuestions(t *testing.T) {
	w := newWorld(t)
	first, second := w.begin(app, options(3)), w.begin("org.a.C", options(3))
	w.question()
	if err := run([]string{"end"}); err != nil {
		t.Error(err)
	}
	began := time.Now()
	for _, x := range []*try{second, first} {
		if got := x.answered(); got != "refused" {
			t.Errorf("got %s", got)
		}
	}
	if took := time.Since(began); took > 400*time.Millisecond {
		t.Errorf("it took %v", took)
	}
}

// The pointer is in the pictures only where the program has asked for that.
func TestThePointer(t *testing.T) {
	w := newWorld(t)
	for i, asked := range []string{"", "1", "2", "4"} {
		wants := persists(keptDP1)
		delete(wants, "cursor_mode")
		if asked != "" {
			wants["cursor_mode"] = []any{"u", json.Number(asked)}
		}
		w.begin(fmt.Sprint("org.a.P", i), wants).unasked()
	}
	w.lock.Lock()
	defer w.lock.Unlock()
	if got := fmt.Sprint(w.cursors); got != "[1 1 2 1]" {
		t.Errorf("got %s", got)
	}
}

// Hyprland's portal gives one stream, and anything else is not handed on.
func TestTheStreams(t *testing.T) {
	one := []any{uint32(42), map[string]any{"source_type": uint32(1)}}
	for name, value := range map[string]any{"none": []any{}, "two": []any{one, one}, "odd": []any{[]any{"x", one[1]}},
		"half": []any{one[:1]}, "nothing": nil} {
		if got, err := streamsOf(value, choice{Screen: "DP-1"}); err == nil {
			t.Errorf("%s: %v", name, got)
		}
	}
	if _, err := streamsOf([]any{one}, choice{Screen: "DP-1"}); err != nil {
		t.Error(err)
	}
}
