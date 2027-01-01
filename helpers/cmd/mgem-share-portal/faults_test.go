// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"fmt"
	"os"
	"strings"
	"testing"
	"time"

	"mgem/helpers/internal/portal"
)

// logind makes one that says this of the session, or nothing where it is not given a value.
func (w *world) logind(property string, value ...any) {
	w.t.Helper()
	bus := own(w.t, "org.freedesktop.login1")
	w.t.Setenv("DBUS_SYSTEM_BUS_ADDRESS", os.Getenv("DBUS_SESSION_BUS_ADDRESS"))
	go func() {
		for {
			m, err := bus.Read()
			if err != nil {
				return
			}
			if m.Member == "Get" && m.Path == "/org/freedesktop/login1/session/auto" && m.Body[1] == property &&
				len(value) == 1 {
				bus.Send(m.Reply(portal.Argument("v", []any{"b", value[0]})))
			} else if m.Member == "Get" && property != "" {
				bus.Send(m.Refuse(property, "no"))
			}
		}
	}()
}

// The person who is at the computer can share, and so can one where no logind knows of sessions.
func TestWhoIsAtTheComputer(t *testing.T) {
	for name, login := range map[string]func(w *world){
		"this one":   func(w *world) { w.logind("Active", true) },
		"no logind":  func(w *world) { w.t.Setenv("DBUS_SYSTEM_BUS_ADDRESS", os.Getenv("DBUS_SESSION_BUS_ADDRESS")) },
		"no session": func(w *world) { w.logind("org.freedesktop.DBus.Error.UnknownObject") },
	} {
		t.Run(name, func(t *testing.T) {
			w := newWorld(t)
			login(w)
			w.shares(app, theScreen)
		})
	}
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
