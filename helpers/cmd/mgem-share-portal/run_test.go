// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"bufio"
	"bytes"
	"encoding/json"
	"fmt"
	"io"
	"net"
	"os"
	"path/filepath"
	"reflect"
	"slices"
	"strings"
	"sync"
	"syscall"
	"testing"
	"time"

	"mgem/helpers/internal/dbus"
	"mgem/helpers/internal/dbus/bustest"
	"mgem/helpers/internal/portal"
	"mgem/helpers/internal/sharing"
)

const app = "org.a.B"

// What hyprctl tells of: a screen that is turned with a scale, one that is not, and three windows, of which the last
// asks for a password.
const (
	madeScreens = `[{"name": "DP-1", "make": "Dell", "model": "U2723", "serial": "7", "width": 3840, "height": 2160, "scale": 1.5,
		"transform": 0, "disabled": false}, {"name": "DP-2", "make": "X", "model": "", "serial": "", "width": 1920,
		"height": 1080, "scale": 1, "transform": 1, "disabled": false}]`
	madeWindows = `[{"address": "0xa1", "stableId": "18000001", "class": "kitty", "title": "one[HA>]", "mapped": true},
		{"address": "0xb2", "stableId": "18000002", "class": "firefox", "title": "", "mapped": true},
		{"address": "0xc3", "stableId": "18000003", "class": "pinentry-x", "title": "three", "mapped": true}]`
)

// hyprctl is a made-up one that answers from files.
const hyprctl = `#!/bin/sh
case "$*" in
"-j monitors") cat "$XDG_RUNTIME_DIR/screens" ;;
"-j clients") cat "$XDG_RUNTIME_DIR/windows" ;;
"-j locked") cat "$XDG_RUNTIME_DIR/locked" ;;
"repl "*) cat "$XDG_RUNTIME_DIR/seen" ;;
"-j getprop address:0xc3 no_screen_share") echo '{"no_screen_share": true}' ;;
"-j getprop "*) echo '{"no_screen_share": false}' ;;
*) exit 1 ;;
esac
`

// asks is a made-up window: it notes the question, waits for a file with the answer and hands that on.
const asks = `cat /proc/self/fd/4 > "$XDG_RUNTIME_DIR/question.new"; mv "$XDG_RUNTIME_DIR/question.new" "$XDG_RUNTIME_DIR/question"
until [ -e "$XDG_RUNTIME_DIR/answer" ]; do echo 1 >&3; sleep 0.02; done
cat "$XDG_RUNTIME_DIR/answer" >&3; rm "$XDG_RUNTIME_DIR/answer" "$XDG_RUNTIME_DIR/question"`

// The portal of whoever runs the tests is left alone.
func TestMain(m *testing.M) {
	hyprlandsFile = "/nowhere"
	os.Exit(m.Run())
}

// world is this program on a bus of its own, with a made-up portal before it, and Hyprland, its portal and mgem-shell
// behind it.
type world struct {
	t      *testing.T
	folder string
	// front is the portal, which alone may ask.
	front *dbus.Conn
	owner string
	// hyprlands is the made-up portal of Hyprland.
	hyprlands *dbus.Conn
	// events is Hyprland's connection, and ended has what run returns.
	events net.Conn
	ended  chan error
	lists  chan []entry
	shell  net.Conn
	number int
	// gone has the paths of the sessions that the portal was told of as closed.
	gone []string
	// settling is the question by which the part hears that the portal has written all, where it came meanwhile.
	settling *dbus.Message
	// answers are those that came while another one was waited for.
	answers map[uint32]string

	lock sync.Mutex
	// calls are what Hyprland's portal was asked, and picked what it was told by what it started.
	calls  []string
	picked []string
	// shared is the kind of the last of these, as the portal numbers them.
	shared string
	// cursors are what it was told of the pointer.
	cursors []any
	// before is done when a member is called there, and silent are those that get no answer.
	before map[string]func()
	silent []string
	// other makes it one that chooses by itself, without asking what was chosen, and kind what it says it shares then.
	other bool
	kind  string
}

func (w *world) put(name, text string) {
	w.t.Helper()
	file := filepath.Join(w.folder, name)
	if err := os.WriteFile(file+".new", []byte(text), 0o600); err != nil {
		w.t.Fatal(err)
	}
	if err := os.Rename(file+".new", file); err != nil {
		w.t.Fatal(err)
	}
}

// shorten changes how long the next world waits, for this test.
func shorten(t *testing.T, change func(*limits)) {
	before := usual
	change(&usual)
	t.Cleanup(func() { usual = before })
}

func own(t *testing.T, name string) *dbus.Conn {
	t.Helper()
	bus, err := dbus.Session()
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { bus.Close() })
	if _, err := bus.Request(&dbus.Message{Destination: dbus.Bus, Path: "/org/freedesktop/DBus", Interface: dbus.Bus,
		Member: "RequestName", Body: []any{name, uint32(0)}}); err != nil {
		t.Fatal(err)
	}
	return bus
}

func newWorld(t *testing.T) *world {
	t.Helper()
	bustest.Start(t)
	w := &world{t: t, folder: t.TempDir(), ended: make(chan error, 1), lists: make(chan []entry, 50), before: map[string]func(){},
		answers: map[uint32]string{}}
	for name, value := range map[string]string{"XDG_RUNTIME_DIR": w.folder, "HYPRLAND_INSTANCE_SIGNATURE": "made-up",
		"WAYLAND_DISPLAY": "wayland-9", "PATH": w.folder + ":" + os.Getenv("PATH")} {
		t.Setenv(name, value)
	}
	// Without logind there is one person at the computer.
	t.Setenv("DBUS_SYSTEM_BUS_ADDRESS", "unix:path="+filepath.Join(w.folder, "no-bus"))
	w.put("hyprctl", hyprctl)
	os.Chmod(filepath.Join(w.folder, "hyprctl"), 0o755)
	w.put("screens", madeScreens)
	w.put("windows", madeWindows)
	w.put("locked", `{"locked": false}`)
	w.put("seen", `{"closed": ""}`)
	usual, place := page, filepath.Join(w.folder, "hypr", "made-up")
	page = portal.Window{Command: []string{"sh", "-c", asks}, Starting: 5 * time.Second, Silence: 5 * time.Second,
		Grace: 200 * time.Millisecond}
	t.Cleanup(func() { page = usual })
	if err := os.MkdirAll(place, 0o700); err != nil {
		t.Fatal(err)
	}
	events, err := net.Listen("unix", filepath.Join(place, ".socket2.sock"))
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { events.Close() })
	w.openBar()
	w.front = own(t, "org.freedesktop.portal.Desktop")
	if _, err := w.front.Request(&dbus.Message{Destination: dbus.Bus, Path: "/org/freedesktop/DBus", Interface: dbus.Bus,
		Member: "AddMatch", Body: []any{"type='signal',interface='" + portal.SessionInterface + "'"}}); err != nil {
		t.Fatal(err)
	}
	w.hyprlands = own(t, hyprlandsName)
	go w.answer(w.hyprlands)
	go func() { w.ended <- run(nil) }()
	if w.events, err = events.Accept(); err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() {
		w.events.Close()
		select {
		case err := <-w.ended:
			if err != nil {
				t.Error(err)
			}
		case <-time.After(5 * time.Second):
			t.Error("it goes on without Hyprland")
		}
	})
	for range 100 {
		if w.owner, err = w.front.Owner(sharing.Name); err == nil {
			return w
		}
		time.Sleep(20 * time.Millisecond)
	}
	t.Fatal(err)
	return nil
}

// openBar is the made-up mgem-shell.
func (w *world) openBar() {
	listener, err := net.Listen("unix", filepath.Join(w.folder, "mgem-sharing-wayland-9"))
	if err != nil {
		w.t.Fatal(err)
	}
	w.t.Cleanup(func() { listener.Close() })
	go func() {
		for {
			conn, err := listener.Accept()
			if err != nil {
				return
			}
			w.lock.Lock()
			w.shell = conn
			w.lock.Unlock()
			for in := bufio.NewScanner(conn); in.Scan(); {
				var list []entry
				json.Unmarshal(in.Bytes(), &list)
				w.lists <- list
			}
			w.lists <- nil
		}
	}()
}

// bar waits until the bar shows so many things.
func (w *world) bar(count int) []entry {
	w.t.Helper()
	for {
		select {
		case list := <-w.lists:
			if len(list) == count {
				return list
			}
		case <-time.After(5 * time.Second):
			w.t.Fatalf("the bar never shows %d", count)
		}
	}
}

func (w *world) press(line string) {
	w.lock.Lock()
	defer w.lock.Unlock()
	fmt.Fprintln(w.shell, line)
}

// answer is Hyprland's portal. As the real one it has a program tell it what is chosen, and waits for that.
func (w *world) answer(bus *dbus.Conn) {
	for {
		m, err := bus.Read()
		if err != nil {
			return
		}
		if m.Type != dbus.MethodCall {
			continue
		}
		name := m.Member
		if m.Interface == portal.SessionInterface {
			name += " " + string(m.Path)
		} else {
			name += " " + string(m.Body[1].(dbus.ObjectPath))
		}
		w.lock.Lock()
		w.calls = append(w.calls, name)
		before, silent, other, kind := w.before[m.Member], slices.Contains(w.silent, m.Member), w.other, w.kind
		w.lock.Unlock()
		if before != nil {
			before()
		}
		if silent {
			continue
		}
		var reply *dbus.Message
		switch m.Member {
		case "Close":
			reply = m.Reply()
		case "CreateSession":
			reply = m.Reply(uint32(0), dbus.Dict{})
		case "SelectSources":
			values, _ := m.Plain()
			w.lock.Lock()
			w.cursors = append(w.cursors, values[3].(map[string]any)["cursor_mode"])
			w.lock.Unlock()
			if other {
				reply = m.Reply(uint32(0), dbus.Dict{})
				break
			}
			var out bytes.Buffer
			code := uint32(0)
			if err := handOn(theList, &out); err != nil {
				code = 1
			}
			// A program that comes right after gets nothing.
			if again := handOn(theList, io.Discard); again == nil {
				w.t.Error("the choice was given twice")
			}
			w.lock.Lock()
			w.picked = append(w.picked, strings.TrimSpace(out.String()))
			if strings.Contains(out.String(), "/window:") {
				w.shared = "2"
			} else {
				w.shared = "1"
			}
			w.lock.Unlock()
			reply = m.Reply(code, dbus.Dict{})
		case "Start":
			w.lock.Lock()
			if kind == "" {
				kind = w.shared
			}
			w.lock.Unlock()
			reply = m.Reply(uint32(0), dbus.Dict{"streams": portal.Argument("a(ua{sv})", []any{[]any{json.Number("42"),
				map[string]any{"size": []any{"(ii)", []any{json.Number("100"), json.Number("50")}},
					"source_type": []any{"u", json.Number(kind)}, "pipewire-serial": []any{"t", json.Number("5000000000")},
					"other": []any{"s", "x"}}}})})
		}
		bus.Send(reply)
	}
}

func (w *world) asked() (calls, picked string) {
	w.lock.Lock()
	defer w.lock.Unlock()
	return strings.Join(w.calls, ", "), strings.Join(w.picked, ", ")
}

// closed waits until Hyprland's portal was asked to close the sessions of these, each once.
func (w *world) closed(all ...*try) {
	w.t.Helper()
	calls := ""
	for range 100 {
		calls, _ = w.asked()
		if !slices.ContainsFunc(all, func(x *try) bool { return strings.Count(calls, "Close "+string(x.session)) != 1 }) {
			return
		}
		time.Sleep(20 * time.Millisecond)
	}
	w.t.Errorf("not each was closed once: %s", calls)
}

// told checks that the portal was told that the sessions of these, and no others, are closed.
func (w *world) told(all ...*try) {
	w.t.Helper()
	// Signals from before this answer are there by then.
	w.replied(w.call(portal.Path, "org.freedesktop.DBus.Properties", "GetAll", interfaceName))
	var want []string
	for _, x := range all {
		want = append(want, string(x.session))
	}
	slices.Sort(want)
	slices.Sort(w.gone)
	if !slices.Equal(w.gone, want) {
		w.t.Errorf("the portal was told of %q, not %q", w.gone, want)
	}
}

func (w *world) hyprlandsPortal(change func()) {
	w.lock.Lock()
	defer w.lock.Unlock()
	change()
}

// try is one sharing of a program.
type try struct {
	w               *world
	id              string
	session, handle dbus.ObjectPath
	number          uint32
}

// call sends one without waiting for its answer.
func (w *world) call(path dbus.ObjectPath, of, member string, arguments ...any) uint32 {
	w.t.Helper()
	number, err := w.front.Call(&dbus.Message{Destination: w.owner, Path: path, Interface: of, Member: member, Body: arguments})
	if err != nil {
		w.t.Fatal(err)
	}
	return number
}

// replied waits for the answer to a call: its values as JSON, or "refused".
func (w *world) replied(number uint32) string {
	w.t.Helper()
	w.front.Patience = 5 * time.Second
	late := time.AfterFunc(8*time.Second, func() { w.front.Close() })
	defer late.Stop()
	for {
		if answer, came := w.answers[number]; came {
			delete(w.answers, number)
			return answer
		}
		m, err := w.front.Read()
		if err != nil {
			w.t.Fatalf("no answer: %v", err)
		}
		switch m.Type {
		case dbus.MethodCall:
			w.settling = m
		case dbus.Signal:
			if m.Member == "Closed" {
				w.gone = append(w.gone, string(m.Path))
			}
		case dbus.Error:
			w.answers[m.Answers] = "refused"
		case dbus.MethodReturn:
			values, err := m.Plain()
			if err != nil {
				w.t.Fatal(err)
			}
			text, _ := json.Marshal(values)
			w.answers[m.Answers] = string(text)
		}
	}
}

// begin has a program ask to share, with options as {type, value}.
func (w *world) begin(id string, options map[string]any) *try {
	w.t.Helper()
	x := w.prepare(id, options)
	x.start()
	return x
}

// start has the program ask, when it has said what it wants.
func (x *try) start() {
	x.w.t.Helper()
	x.number = x.w.call(portal.Path, interfaceName, "Start", x.handle, x.session, x.id, "", dbus.Dict{})
}

// prepare has a program say what it wants.
func (w *world) prepare(id string, options map[string]any) *try {
	w.t.Helper()
	w.number++
	x := &try{w: w, id: id, handle: dbus.ObjectPath(fmt.Sprintf("/request/1_1/r%d", w.number)),
		session: dbus.ObjectPath(fmt.Sprintf("/session/1_1/s%d", w.number))}
	if got := w.replied(w.call(portal.Path, interfaceName, "CreateSession", x.handle, x.session, id, dbus.Dict{})); got != "[0,{}]" {
		w.t.Fatalf("CreateSession: %s", got)
	}
	body, err := dbus.Arguments("a{sv}", []any{options})
	if err != nil {
		w.t.Fatal(err)
	}
	if got := w.replied(w.call(portal.Path, interfaceName, "SelectSources", x.handle, x.session, id, body[0])); got != "[0,{}]" {
		w.t.Fatalf("SelectSources: %s", got)
	}
	return x
}

func options(types int, more ...any) map[string]any {
	all := map[string]any{"types": []any{"u", types}, "cursor_mode": []any{"u", json.Number("2")}}
	for i := 0; i < len(more); i += 2 {
		all[more[i].(string)] = more[i+1]
	}
	return all
}

// persists are the options of a program that wants to share again, with what the portal has kept, or without.
func persists(kept string) map[string]any {
	all := options(3, "persist_mode", []any{"u", json.Number("2")})
	if kept != "" {
		all["restore_data"] = []any{"(suv)", []any{keeper, json.Number("1"), []any{"s", kept}}}
	}
	return all
}

// question waits for the window and returns what it was given.
func (w *world) question() question {
	w.t.Helper()
	for range 250 {
		var q question
		if text, err := os.ReadFile(filepath.Join(w.folder, "question")); err == nil {
			if err := json.Unmarshal(text, &q); err != nil {
				w.t.Fatal(err)
			}
			return q
		}
		time.Sleep(20 * time.Millisecond)
	}
	w.t.Fatal("no question")
	return question{}
}

func (w *world) nothingAsked(when string) {
	w.t.Helper()
	if _, err := os.Stat(filepath.Join(w.folder, "question")); err == nil {
		w.t.Errorf("a question %s", when)
	}
}

func (x *try) answered() string {
	x.w.t.Helper()
	return x.w.replied(x.number)
}

// shares has the person choose, and checks that it is shared.
func (w *world) shares(id, answer string) *try {
	w.t.Helper()
	x := w.begin(id, options(3))
	w.question()
	w.put("answer", answer+"\n")
	if got := x.answered(); !strings.HasPrefix(got, `[0,{"streams":[[42,`) {
		w.t.Fatalf("got %s", got)
	}
	return x
}

// asks checks that there is a question, and has the person answer it. It returns the answer that the program gets.
func (x *try) asks(answer string) string {
	x.w.t.Helper()
	x.w.question()
	x.w.put("answer", answer+"\n")
	return x.answered()
}

// unasked checks that a sharing begins without a question.
func (x *try) unasked() {
	x.w.t.Helper()
	if got := x.answered(); !strings.HasPrefix(got, "[0,") {
		x.w.t.Errorf("it is not shared again: %s", got)
	}
	x.w.nothingAsked("came")
}

// ends has a program end its session.
func (x *try) ends() {
	x.w.t.Helper()
	x.w.replied(x.w.call(x.session, portal.SessionInterface, "Close"))
}

const (
	theScreen = `{"answer": "share", "screen": "DP-1"}`
	theWindow = `{"answer": "share", "window": "0xa1"}`
	// theList is what Hyprland's portal gives of the windows.
	theList = "9[HC>]a[HT>]b[HE>]7[HA>]11[HC>]kitty[HT>]one[HE>]161[HA>]"
	keptDP1 = `{"name":"DP-1","make":"Dell","model":"U2723","serial":"7"}`
)

func TestChoices(t *testing.T) {
	w := newWorld(t)
	for _, one := range []struct{ answer, picked, what string }{
		{theScreen, "[SELECTION]/screen:DP-1", "Screen: U2723"},
		{theWindow, "[SELECTION]/window:11", "Window: one[HA>]"},
		{`{"answer": "share", "screen": "DP-1", "part": [15, 30, 301, 300]}`, "[SELECTION]/region:DP-1@10,20,201,200", "Part of U2723"},
		// The screen that is turned.
		{`{"answer": "share", "screen": "DP-2", "part": [0, 1000, 1080, 920]}`, "[SELECTION]/region:DP-2@0,1000,1080,920", "Part of DP-2"},
	} {
		x := w.begin(app, options(3))
		q := w.question()
		if q.Asker != app || !q.Named || q.Again || !q.WantsScreens || !q.WantsWindows ||
			!reflect.DeepEqual(q.Screens, []screenLine{{"DP-1", "U2723"}, {"DP-2", "DP-2"}}) ||
			!reflect.DeepEqual(q.Windows, []windowLine{{"0xa1", "one[HA>]", "kitty"}, {"0xb2", "", "firefox"}}) {
			t.Errorf("asked %+v", q)
		}
		if calls, _ := w.asked(); calls != "" {
			t.Errorf("Hyprland's portal was asked %s before the person", calls)
		}
		w.put("answer", one.answer+"\n")
		kind := 1
		if one.answer == theWindow {
			kind = 2
		}
		if got := x.answered(); got != fmt.Sprintf(`[0,{"streams":[[42,{"pipewire-serial":5000000000,"size":[100,50],"source_type":%d}]]}]`, kind) {
			t.Errorf("got %s", got)
		}
		calls, picked := w.asked()
		if want := fmt.Sprintf("CreateSession %s, SelectSources %[1]s, Start %[1]s", x.session); calls != want || picked != one.picked {
			t.Errorf("%s: asked %s, and told %s", one.answer, calls, picked)
		}
		if list := w.bar(1); list[0].Who != app || list[0].What != one.what || time.Now().Unix()-list[0].Since > 5 {
			t.Errorf("the bar shows %+v", list)
		}
		// The program ends it, and the portal need not be told of that.
		if got := w.replied(w.call(x.session, portal.SessionInterface, "Close")); got != "null" && got != "[]" {
			t.Errorf("Close: %s", got)
		}
		w.bar(0)
		if calls, _ := w.asked(); !strings.HasSuffix(calls, "Close "+string(x.session)) || len(w.gone) != 0 {
			t.Errorf("asked %s, told %v", calls, w.gone)
		}
		w.hyprlandsPortal(func() { w.calls, w.picked = nil, nil })
		time.Sleep(1100 * time.Millisecond) // The bar is connected again only then.
	}
}

// Whatever comes from the window is checked, and no question leads to a sharing by itself.
func TestWhatIsNotShared(t *testing.T) {
	number := 0
	for answer, want := range map[string]string{
		`{"answer": "cancel"}`:                   "[1,{}]",
		`{"answer": "cancel", "screen": "DP-1"}`: "[1,{}]",
		`{"screen": "DP-1"}`:                     "refused",
		`nothing`:                                "refused",
		`{"answer": "share"}`:                    "refused",
		`{"answer": "share", "screen": "DP-9"}`:  "refused",
		`{"answer": "share", "window": "0xa2"}`:  "refused",
		`{"answer": "share", "window": "0xc3"}`:  "refused",
		`{"answer": "share", "screen": "DP-1", "part": [3800, 0, 100, 100]}`:           "refused",
		`{"answer": "share", "screen": "DP-1", "part": [-5, 0, 100, 100]}`:             "refused",
		`{"answer": "share", "screen": "DP-1", "part": [0, 0, 5, 100]}`:                "refused",
		`{"answer": "share", "screen": "DP-1", "part": [0, 0, 100]}`:                   "refused",
		`{"answer": "share", "screen": "DP-2", "part": [0, 0, 1920, 1080]}`:            "refused",
		`{"answer": "share", "screen": "DP-1", "part": [9223372036854775807,0,16,16]}`: "refused",
	} {
		number++
		// The bus takes no path with the answer in it.
		t.Run(fmt.Sprint("answer", number), func(t *testing.T) {
			w := newWorld(t)
			x := w.begin(app, options(3))
			w.question()
			w.put("answer", answer+"\n")
			if got := x.answered(); got != want {
				t.Errorf("%s: got %s", answer, got)
			}
			if calls, _ := w.asked(); calls != "" {
				t.Errorf("%s: Hyprland's portal was asked %s", answer, calls)
			}
		})
	}
}

// What a program has not asked for is not offered, and one without an ID is called by its file.
func TestTheQuestion(t *testing.T) {
	w := newWorld(t)
	x := w.begin("", options(1, "persist_mode", []any{"u", json.Number("2")}))
	// The path of the session names the first connection to the bus, which is the test's own.
	mine, _ := os.Readlink("/proc/self/exe")
	if q := w.question(); q.Named || q.Asker != filepath.Base(mine) || q.Again || q.WantsWindows || len(q.Windows) != 0 {
		t.Errorf("asked %+v", q)
	}
	w.put("answer", `{"answer": "cancel"}`+"\n")
	x.answered()
}

func TestTheNextTime(t *testing.T) {
	w := newWorld(t)
	shares := func(id, kept, answer string) (string, bool) {
		x := w.begin(id, persists(kept))
		asked := false
		if answer != "" {
			asked = w.question().Again
			w.put("answer", answer+"\n")
		}
		got := x.answered()
		w.nothingAsked("is left")
		w.replied(w.call(x.session, portal.SessionInterface, "Close"))
		return got, asked
	}
	restores := func(got string) bool {
		quoted, _ := json.Marshal(keptDP1)
		return strings.Contains(got, `"persist_mode":2,"restore_data":["mgem",1,`+string(quoted)+`]`)
	}
	ticked := `{"answer": "share", "screen": "DP-1", "again": true}`
	if got, offered := shares(app, "", ticked); !offered || !restores(got) {
		t.Errorf("offered: %v, got %s", offered, got)
	}
	if got, _ := shares(app, "", theScreen); strings.Contains(got, "restore_data") || !strings.HasPrefix(got, "[0,") {
		t.Errorf("without the tick: %s", got)
	}
	if got, _ := shares(app, keptDP1, ""); !restores(got) {
		t.Errorf("what was kept: %s", got)
	}
	for _, answer := range []string{`{"answer": "share", "window": "0xa1", "again": true}`,
		`{"answer": "share", "screen": "DP-1", "part": [0, 0, 100, 100], "again": true}`} {
		if got, _ := shares(app, "", answer); strings.Contains(got, "restore_data") || !strings.HasPrefix(got, "[0,") {
			t.Errorf("%s: %s", answer, got)
		}
	}
	if got, offered := shares("", "", ticked); offered || strings.Contains(got, "restore_data") {
		t.Errorf("without an ID: offered %v, got %s", offered, got)
	}
	// Each of these has to ask.
	for _, kept := range []string{strings.Replace(keptDP1, `"7"`, `"8"`, 1), strings.Replace(keptDP1, "DP-1", "DP-3", 1),
		"DP-1", "{}", `{"name":"DP-1"}`} {
		if got, _ := shares(app, kept, theScreen); !strings.HasPrefix(got, "[0,") {
			t.Errorf("%s: %s", kept, got)
		}
	}
	if got, _ := shares("", keptDP1, theScreen); !strings.HasPrefix(got, "[0,") {
		t.Errorf("what another has, without an ID: %s", got)
	}
}

// Nothing begins under the lock or a password question, by whichever way.
func TestWhileItMayNot(t *testing.T) {
	guard := func(w *world) *os.File {
		file, err := os.OpenFile(filepath.Join(w.folder, "mgem-lock.guard"), os.O_RDWR|os.O_CREATE, 0o600)
		if err != nil {
			t.Fatal(err)
		}
		if err := syscall.Flock(int(file.Fd()), syscall.LOCK_EX); err != nil {
			t.Fatal(err)
		}
		t.Cleanup(func() { file.Close() })
		return file
	}
	for name, close := range map[string]func(*world){
		"the guard": func(w *world) { guard(w) },
		"locked":    func(w *world) { w.put("locked", `{"locked": true}`) },
		"password":  func(w *world) { w.put("seen", `{"closed": "password"}`) },
		"an unreadable guard": func(w *world) {
			if err := os.Symlink("mgem-lock.guard", filepath.Join(w.folder, "mgem-lock.guard")); err != nil {
				t.Fatal(err)
			}
		},
		"another person":  func(w *world) { w.logind(false) },
		"a silent logind": func(w *world) { w.logind(nil) },
		"no answer":       func(w *world) { w.put("locked", `unknown request`) },
		"odd answer":      func(w *world) { w.put("seen", `{}`) },
	} {
		t.Run(name, func(t *testing.T) {
			w := newWorld(t)
			// An answer given before.
			x := w.begin("org.a.Before", options(3))
			w.question()
			close(w)
			w.put("answer", theScreen+"\n")
			if got := x.answered(); got != "refused" {
				t.Errorf("an answer from before: %s", got)
			}
			if got := w.begin(app, options(3)).answered(); got != "refused" {
				t.Errorf("a question: %s", got)
			}
			if got := w.begin("org.a.Kept", persists(keptDP1)).answered(); got != "refused" {
				t.Errorf("what was kept: %s", got)
			}
			if calls, _ := w.asked(); calls != "" {
				t.Errorf("Hyprland's portal was asked %s", calls)
			}
			w.nothingAsked("came")
		})
	}
	t.Run("but soon after", func(t *testing.T) {
		w := newWorld(t)
		w.put("locked", `{"locked": true}`)
		for range 4 {
			w.begin(app, options(3)).answered()
		}
		w.put("locked", `{"locked": false}`)
		began := time.Now()
		x := w.begin(app, options(3))
		w.question()
		if took := time.Since(began); took > 900*time.Millisecond {
			t.Errorf("the question came after %v", took)
		}
		w.put("answer", theScreen+"\n")
		x.answered()
	})
	t.Run("while Hyprland's portal begins", func(t *testing.T) {
		w := newWorld(t)
		w.hyprlandsPortal(func() { w.before["Start"] = func() { guard(w) } })
		x := w.begin(app, persists(keptDP1))
		if got := x.answered(); got != "refused" {
			t.Errorf("got %s", got)
		}
		if calls, _ := w.asked(); !strings.HasSuffix(calls, "Close "+string(x.session)) {
			t.Errorf("it goes on: %s", calls)
		}
	})
}

func TestTheLock(t *testing.T) {
	w := newWorld(t)
	notices := own(t, "org.freedesktop.Notifications")
	first, second := w.shares(app, theScreen), w.shares("org.a.C", theWindow)
	w.bar(2)
	waits := w.begin("org.a.D", options(3))
	w.question()
	file, err := os.OpenFile(filepath.Join(w.folder, "mgem-lock.guard"), os.O_RDWR|os.O_CREATE, 0o600)
	if err != nil {
		t.Fatal(err)
	}
	defer file.Close()
	syscall.Flock(int(file.Fd()), syscall.LOCK_EX)
	began := time.Now()
	if err := run([]string{"end"}); err != nil {
		t.Error(err)
	}
	if took := time.Since(began); took > ending {
		t.Errorf("it took %v", took)
	}
	calls, _ := w.asked()
	for _, x := range []*try{first, second} {
		if !strings.Contains(calls, "Close "+string(x.session)) {
			t.Errorf("%s goes on: %s", x.session, calls)
		}
	}
	if got := waits.answered(); got != "refused" {
		t.Errorf("the question: %s", got)
	}
	w.bar(0)
	w.told(first, second, waits)
	// The notice comes once the lock is open.
	told := make(chan *dbus.Message, 1)
	go func() {
		for {
			m, err := notices.Read()
			if err != nil {
				return
			}
			if m.Member == "Notify" {
				notices.Send(m.Reply(uint32(1)))
				told <- m
			}
		}
	}()
	select {
	case m := <-told:
		t.Errorf("a notice under the lock: %+v", m.Body)
	case <-time.After(300 * time.Millisecond):
	}
	syscall.Flock(int(file.Fd()), syscall.LOCK_UN)
	select {
	case m := <-told:
		if text := m.Body[4]; text != app+": Screen: U2723\norg.a.C: Window: one[HA&gt;]\nIt ends when the screen is locked, and when another person takes over the computer." {
			t.Errorf("the notice says %q", text)
		}
	case <-time.After(5 * time.Second):
		t.Error("no notice")
	}
}

// stand starts a made-up portal of Hyprland's: a program that sleeps, known by its file.
func stand(t *testing.T) *os.Process {
	t.Helper()
	text, err := os.ReadFile("/usr/bin/sleep")
	if err != nil {
		t.Skip(err)
	}
	usual := hyprlandsFile
	hyprlandsFile = filepath.Join(t.TempDir(), "sleep")
	t.Cleanup(func() { hyprlandsFile = usual })
	if err := os.WriteFile(hyprlandsFile, text, 0o755); err != nil {
		t.Fatal(err)
	}
	process, err := os.StartProcess(hyprlandsFile, []string{"sleep", "60"}, &os.ProcAttr{})
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { process.Kill() })
	return process
}

// goesOn checks that such a one was not ended.
func goesOn(t *testing.T, process *os.Process) {
	t.Helper()
	time.Sleep(100 * time.Millisecond)
	if pid, err := syscall.Wait4(process.Pid, nil, syscall.WNOHANG, nil); pid != 0 || err != nil {
		t.Errorf("it has ended: %v", err)
	}
}

// killed checks that such a one does not go on.
func killed(t *testing.T, process *os.Process) {
	t.Helper()
	ended := make(chan *os.ProcessState, 1)
	go func() { state, _ := process.Wait(); ended <- state }()
	select {
	case state := <-ended:
		if state.Success() {
			t.Error("it has ended by itself")
		}
	case <-time.After(3 * time.Second):
		t.Error("Hyprland's portal goes on")
	}
}

// Where the part or Hyprland's portal hangs, that is killed, and soon.
func TestWhatHangsIsStopped(t *testing.T) {
	t.Run("Hyprland's portal", func(t *testing.T) {
		w := newWorld(t)
		w.shares(app, theScreen)
		process := stand(t)
		w.hyprlandsPortal(func() { w.silent = []string{"Close"} })
		began := time.Now()
		if err := run([]string{"end"}); err != nil {
			t.Error(err)
		}
		if took := time.Since(began); took > time.Second {
			t.Errorf("the lock waits for %v", took)
		}
		killed(t, process)
	})
	t.Run("the part", func(t *testing.T) {
		bustest.Start(t)
		own(t, sharing.Name)
		process := stand(t)
		began := time.Now()
		if err := run([]string{"end"}); err == nil {
			t.Error("no error")
		}
		if took := time.Since(began); took > time.Second {
			t.Errorf("the lock waits for %v", took)
		}
		killed(t, process)
	})
	t.Run("one without the part", func(t *testing.T) {
		bustest.Start(t)
		process := stand(t)
		if err := run([]string{"end"}); err != nil {
			t.Error(err)
		}
		killed(t, process)
	})
	t.Run("one whose file was replaced", func(t *testing.T) {
		bustest.Start(t)
		process := stand(t)
		if err := os.Remove(hyprlandsFile); err != nil {
			t.Fatal(err)
		}
		run([]string{"end"})
		killed(t, process)
	})
	t.Run("one from before the part", func(t *testing.T) {
		process := stand(t)
		newWorld(t)
		killed(t, process)
	})
	t.Run("but not by a second part", func(t *testing.T) {
		newWorld(t)
		process := stand(t)
		if err := serve(); err == nil {
			t.Error("there are two")
		}
		goesOn(t, process)
	})
	t.Run("but not one of another Hyprland", func(t *testing.T) {
		t.Setenv("HYPRLAND_INSTANCE_SIGNATURE", "another")
		process := stand(t)
		newWorld(t) // It has a bus of its own, and its part begins.
		goesOn(t, process)
		bustest.Start(t)
		if err := run([]string{"end"}); err != nil {
			t.Error(err)
		}
		goesOn(t, process)
	})
	t.Run("one of this Hyprland", func(t *testing.T) {
		t.Setenv("HYPRLAND_INSTANCE_SIGNATURE", "made-up")
		process := stand(t)
		newWorld(t)
		killed(t, process)
	})
	t.Run("nothing is there", func(t *testing.T) {
		bustest.Start(t)
		if err := run([]string{"end"}); err != nil {
			t.Error(err)
		}
	})
}

func TestTheBar(t *testing.T) {
	w := newWorld(t)
	first := w.shares(app, theScreen)
	second := w.shares("org.a.C", theWindow)
	third := w.shares("org.a.D", theWindow)
	list := w.bar(3)
	for i, one := range []*try{first, second, third} {
		if list[i].Who != one.id {
			t.Errorf("the bar shows %+v", list)
		}
	}
	w.press("stop 0")
	w.press("stop it")
	w.press(fmt.Sprintf("stop %d", list[1].Number))
	if left := w.bar(2); left[0].Who != first.id || left[1].Who != third.id {
		t.Errorf("left are %+v", left)
	}
	// mgem-shell ends, and one that is started again learns of all.
	w.lock.Lock()
	w.shell.Close()
	w.lock.Unlock()
	w.bar(2)
	w.press("stop")
	w.bar(0)
	w.closed(first, second, third)
	w.told(first, second, third)
}

// What is shared and goes is no longer shared, whatever has become of it.
func TestWhatGoes(t *testing.T) {
	for name, goes := range map[string]func(w *world){
		"its window":  func(w *world) { fmt.Fprintln(w.events, "closewindow>>a1") },
		"its leave":   func(w *world) { go sharing.Ask(time.Second, sharing.EndOf, "org.a.C") },
		"nothing yet": nil,
	} {
		t.Run(name, func(t *testing.T) {
			w := newWorld(t)
			stays, x := w.shares(app, theScreen), w.shares("org.a.C", theWindow)
			w.bar(2)
			fmt.Fprintln(w.events, "closewindow>>b2")
			fmt.Fprintln(w.events, "monitorremoved>>DP-2")
			if goes == nil {
				time.Sleep(300 * time.Millisecond)
				if calls, _ := w.asked(); strings.Contains(calls, "Close") {
					t.Errorf("asked %s", calls)
				}
				fmt.Fprintln(w.events, "monitorremoved>>DP-1")
				if left := w.bar(1); left[0].Who != x.id {
					t.Errorf("left are %+v", left)
				}
				return
			}
			goes(w)
			if left := w.bar(1); left[0].Who != stays.id {
				t.Errorf("left are %+v", left)
			}
		})
	}
}

// Who takes the leave to share back deletes what the portal keeps of it, which the portal still writes after the end.
func TestTheEndOfOneWaitsForThePortal(t *testing.T) {
	shorten(t, func(l *limits) { l.settling = 300 * time.Millisecond })
	w := newWorld(t)
	x := w.shares(app, theScreen)
	for _, answers := range []bool{true, false} {
		ended := make(chan error, 1)
		go func() {
			_, err := sharing.Ask(5*time.Second, sharing.EndOf, x.id)
			ended <- err
		}()
		late := time.AfterFunc(5*time.Second, func() { w.front.Close() })
		for {
			m, err := w.front.Read()
			if err != nil {
				t.Fatal("the portal is not asked: ", err)
			}
			if m.Type == dbus.Signal && m.Member == "Closed" {
				w.gone = append(w.gone, string(m.Path))
			}
			if m.Type != dbus.MethodCall {
				continue
			}
			if !slices.Equal(w.gone, []string{string(x.session)}) {
				t.Errorf("the portal is asked when it was told of %q", w.gone)
			}
			select {
			case err := <-ended:
				t.Errorf("it has not waited: %v", err)
			case <-time.After(100 * time.Millisecond):
			}
			if answers {
				w.front.Send(m.Reply(portal.Argument("v", []any{"u", 6})))
			}
			break
		}
		late.Stop()
		if err := <-ended; (err == nil) != answers {
			t.Errorf("the portal answers: %v, and it says %v", answers, err)
		}
	}
}

// The one that sends the pictures ends, and the next question works.
func TestHyprlandsPortalEnds(t *testing.T) {
	w := newWorld(t)
	first := w.hyprlands
	w.hyprlandsPortal(func() { w.before["CreateSession"] = func() { first.Close() } })
	z := w.begin("org.a.Early", options(3))
	w.question()
	w.put("answer", theScreen+"\n")
	if got := z.answered(); got != "refused" {
		t.Errorf("without Hyprland's portal: %s", got)
	}
	if err := handOn(theList, io.Discard); err == nil {
		t.Error("what it has not asked for can be had")
	}
	again := own(t, hyprlandsName)
	w.hyprlandsPortal(func() {
		delete(w.before, "CreateSession")
		w.hyprlands = again
	})
	go w.answer(again)
	x := w.shares(app, theScreen)
	w.bar(1)
	w.hyprlands.Close()
	w.bar(0)
	go w.answer(own(t, hyprlandsName))
	w.shares("org.a.C", theWindow)
	w.bar(1)
	w.told(x)
}

// A question is taken back, and so is what has just begun.
func TestTakenBack(t *testing.T) {
	w := newWorld(t)
	x := w.begin(app, options(3))
	w.question()
	closing := w.call(x.handle, "org.freedesktop.impl.portal.Request", "Close")
	if got := x.answered(); got != "refused" {
		t.Errorf("got %s", got)
	}
	w.replied(closing)
	w.hyprlandsPortal(func() { w.silent = []string{"Start"} })
	x = w.begin("org.a.C", persists(keptDP1))
	for range 100 {
		if calls, _ := w.asked(); strings.Contains(calls, "Start") {
			break
		}
		time.Sleep(20 * time.Millisecond)
	}
	w.call(x.handle, "org.freedesktop.impl.portal.Request", "Close")
	if got := x.answered(); got != "refused" {
		t.Errorf("got %s", got)
	}
	if calls, _ := w.asked(); !strings.HasSuffix(calls, "Close "+string(x.session)) {
		t.Errorf("asked %s", calls)
	}
}

// Another program cannot begin a sharing, and what it gets of Hyprland's portal by itself is nothing.
func TestStrangers(t *testing.T) {
	w := newWorld(t)
	stranger := own(t, "org.a.Stranger")
	for member, body := range map[string][]any{
		"CreateSession": {dbus.ObjectPath("/r"), dbus.ObjectPath("/s"), app, dbus.Dict{}},
		"SelectSources": {dbus.ObjectPath("/r"), dbus.ObjectPath("/s"), app, dbus.Dict{}},
		"Start":         {dbus.ObjectPath("/r"), dbus.ObjectPath("/s"), app, "", dbus.Dict{}},
	} {
		got, _ := stranger.Request(&dbus.Message{Destination: w.owner, Path: portal.Path, Interface: interfaceName, Member: member,
			Body: body})
		if got == nil || got.ErrorName != "org.freedesktop.DBus.Error.AccessDenied" {
			t.Errorf("%s: %+v", member, got)
		}
	}
	var out bytes.Buffer
	if err := handOn("1[HC>]a[HT>]b[HE>]161[HA>]", &out); err == nil || out.Len() > 0 {
		t.Errorf("%q, %v", out.String(), err)
	}
}

// No program can have more sessions than it needs, and none keeps out the others with them.
func TestHowManySessions(t *testing.T) {
	w := newWorld(t)
	made, refused := 0, 0
	create := func(from, id string, count int) (refused int) {
		for range count {
			made++
			path := dbus.ObjectPath(fmt.Sprintf("/session/%s/%d", from, made))
			if w.replied(w.call(portal.Path, interfaceName, "CreateSession", dbus.ObjectPath("/r"), path, id, dbus.Dict{})) == "refused" {
				refused++
			}
		}
		return
	}
	for _, one := range []struct{ from, id string }{{"1_1", app}, {"1_2", ""}, {"1_3", ""}, {"1_4", "org.a.C"}} {
		if got := create(one.from, one.id, mostOfOne+2); got != 2 {
			t.Errorf("%d of %+v were refused", got, one)
		}
	}
	if got := create("1_9", app, 1); got != 1 {
		t.Error("another connection of a program with an ID has more")
	}
	for i := range mostSessions/mostOfOne - 4 {
		refused += create("1_1", fmt.Sprintf("org.b.P%d", i), mostOfOne)
	}
	if refused != 0 || create("1_1", "org.b.Last", 1) != 1 {
		t.Errorf("%d were refused before there were %d", refused, mostSessions)
	}
}

// The files that D-Bus, systemd and the portal find the program by have the names that it takes.
func TestTheNameInTheFiles(t *testing.T) {
	for file, line := range map[string]string{
		"mgem-share.portal":               "DBusName=" + sharing.Name,
		sharing.Name + ".service":         "Name=" + sharing.Name,
		"units/mgem-share-portal.service": "BusName=" + sharing.Name,
		"units/mgem-share.conf":           "BindsTo=mgem-share-portal.service",
		"units/xdph.conf":                 "    custom_picker_binary = /usr/libexec/mgem-share-portal",
	} {
		if text, err := os.ReadFile(file); err != nil || !strings.Contains(string(text), "\n"+line+"\n") {
			t.Errorf("%s: %v, without %s", file, err, line)
		}
	}
}
