// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"bytes"
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"testing"
	"time"

	"mgem/helpers/internal/dbus"
)

// made is a keeper on a bus that is made up, with what it says to the bus and to the shell.
type made struct {
	*keeper
	t       *testing.T
	sent    []*dbus.Message
	calls   uint32
	told    bytes.Buffer
	clock   time.Time
	wanted  []drawing
	tidied  map[string]bool
	dropped []string
	// unread is how many the shell was told of last.
	unread  any
	process map[string]uint32
}

func (b *made) Call(m *dbus.Message) (uint32, error) {
	b.calls++
	b.sent = append(b.sent, m)
	return b.calls, nil
}

func (b *made) Send(m *dbus.Message) error { b.sent = append(b.sent, m); return nil }

func (b *made) want(_ *notice, look drawing)           { b.wanted = append(b.wanted, look) }
func (b *made) drop(name string)                       { b.dropped = append(b.dropped, name) }
func (b *made) tidy(used map[string]bool, _ time.Time) { b.tidied = used }

// The programs on the made-up bus: two outside a sandbox and an app in one. ":1.9" has gone.
const script, mail, boxed, away = ":1.1", ":1.2", ":1.3", ":1.9"

func makeKeeper(t *testing.T) *made {
	b := &made{t: t, clock: time.Date(2026, 12, 30, 12, 0, 0, 0, time.UTC),
		process: map[string]uint32{script: 1, mail: 2, boxed: 3}}
	folder := t.TempDir()
	for process, group := range map[int]string{1: "/user.slice/session.scope", 2: "/user.slice/session.scope",
		3: `/user.slice/app.slice/app-flatpak-org.box.App\x2dTwo-33.scope`} {
		b.write(filepath.Join(folder, "proc", fmt.Sprint(process), "cgroup"), "0::"+group+"\n")
	}
	os.Symlink("/usr/bin/mailer (deleted)", filepath.Join(folder, "proc/2/exe"))
	b.start(filepath.Join(folder, "state/notices.json"), filepath.Join(folder, "proc"), "one")
	return b
}

func (b *made) write(path, text string) {
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		b.t.Fatal(err)
	}
	if err := os.WriteFile(path, []byte(text), 0o644); err != nil {
		b.t.Fatal(err)
	}
}

// start makes the keeper and gives it the name on a bus with this id.
func (b *made) start(path, proc, bus string) {
	b.keeper = newKeeper(b, bus, &b.told, path)
	b.keeper.pictures, b.keeper.proc, b.keeper.now = b, proc, func() time.Time { return b.clock }
	b.asked(`{"do": "rules"}`)
	b.heard(&dbus.Message{Type: dbus.MethodReturn, Answers: b.calls, Signature: "u", Body: []any{uint32(1)}})
}

// again ends the keeper and starts another one on a bus with this id.
func (b *made) again(bus string) {
	path, proc := b.store.path, b.proc
	b.end()
	b.told.Reset()
	b.start(path, proc, bus)
}

type hints = dbus.Dict

// notify sends a notice and returns its number, or 0 when it was refused.
func (b *made) notify(from, name string, replaces uint32, title, text string, actions []string,
	more hints, wait int32) uint32 {
	return b.request(&dbus.Message{Member: "Notify", Signature: notifySignature, Sender: from,
		Body: []any{name, replaces, "", title, text, actions, more, wait}})
}

func (b *made) request(m *dbus.Message) uint32 {
	m.Type, m.Path, m.Interface, m.Serial = dbus.MethodCall, servicePath, serviceName, 7
	before, calls := len(b.sent), b.calls
	b.heard(m)
	if b.calls > calls {
		// It has asked who that is.
		answer := &dbus.Message{Type: dbus.MethodReturn, Answers: b.calls, Signature: "u", Body: []any{b.process[m.Sender]}}
		if b.process[m.Sender] == 0 {
			answer = &dbus.Message{Type: dbus.Error, Answers: b.calls, ErrorName: "a.NameHasNoOwner"}
		}
		b.heard(answer)
	}
	for _, reply := range b.sent[before:] {
		if reply.Type == dbus.MethodReturn && len(reply.Body) == 1 {
			id, _ := reply.Body[0].(uint32)
			return id
		}
	}
	return 0
}

// simple sends a notice with a title alone.
func (b *made) simple(from, name, title string) uint32 {
	return b.notify(from, name, 0, title, "", nil, nil, -1)
}

func (b *made) ask(form string, given ...any) { b.asked(fmt.Sprintf(form, given...)) }

// signals returns what programs were told since the last time, such as ":1.2 NotificationClosed 5 2".
func (b *made) signals() []string {
	var found []string
	for _, m := range b.sent {
		if m.Type == dbus.Signal {
			found = append(found, fmt.Sprintf("%s %s %v %v", m.Destination, m.Member, m.Body[0], m.Body[1]))
		}
	}
	b.sent = nil
	return found
}

// lines returns what the shell is told of what has happened since the last time.
func (b *made) lines() []map[string]any {
	for range 100 {
		b.tell()
	}
	var found []map[string]any
	for line := range strings.Lines(b.told.String()) {
		var one map[string]any
		if err := json.Unmarshal([]byte(line), &one); err != nil {
			b.t.Fatal(err)
		}
		found = append(found, one)
		if count, is := one["unread"]; is {
			b.unread = count
		}
	}
	b.told.Reset()
	return found
}

// comes returns the titles of what came on the screen since the last time.
func (b *made) comes() []string {
	var found []string
	for _, line := range b.lines() {
		if line["comes"] == true {
			found = append(found, line["show"].(map[string]any)["title"].(string))
		}
	}
	return found
}

// gone returns the numbers of those that were taken off the screen since the last time.
func (b *made) gone() []uint32 {
	found := []uint32{}
	for _, line := range b.lines() {
		ids, _ := line["gone"].([]any)
		if one, is := line["gone"].(float64); is {
			ids = []any{one}
		}
		for _, id := range ids {
			found = append(found, uint32(id.(float64)))
		}
	}
	return found
}

func (b *made) titles() []string {
	found := []string{}
	for _, n := range b.store.list {
		found = append(found, n.Title)
	}
	return found
}

func (b *made) same(what string, got, want any) {
	b.t.Helper()
	if fmt.Sprint(got) != fmt.Sprint(want) {
		b.t.Errorf("%s: %v, not %v", what, got, want)
	}
}

// signalled is a signal that comes to us from the bus, or from a program that would like to be it.
func signalled(sender, member string, words ...any) *dbus.Message {
	return &dbus.Message{Type: dbus.Signal, Sender: sender, Member: member, Signature: strings.Repeat("s", len(words)), Body: words}
}

func TestANotice(t *testing.T) {
	b := makeKeeper(t)
	b.lines()
	id := b.notify(mail, "Mail", 0, "3 new letters", "<b>Anna</b>\nLars", []string{"default", "", "read", "Mark as read"},
		hints{"urgency": byte(1), "desktop-entry": "org.mail"}, 5000)
	n := b.store.find(id)
	if id == 0 || n == nil {
		t.Fatal("it is not kept")
	}
	b.same("what is shown", b.comes(), []string{"3 new letters"})
	b.same("its text is no markup", n.Text, "<b>Anna</b>\nLars")
	b.same("its time", n.Wait, 5)
	b.same("its icon", n.Icon, "org.mail")
	b.same("its actions", n.Actions, []action{{"default", ""}, {"read", "Mark as read"}})
	b.same("the bell", b.unread, 1)

	b.sent = nil
	b.ask(`{"do": "act", "id": %d, "rev": 1, "action": 1}`, id)
	b.ask(`{"do": "act", "id": %d, "rev": 0, "action": 2}`, id)
	b.ask(`{"do": "act", "id": %d, "rev": 0, "action": -1}`, id)
	b.same("an action of another text, or none", b.signals(), []string{})
	b.ask(`{"do": "act", "id": %d, "rev": 0, "action": 1}`, id)
	b.same("only the program is told", b.signals(), []string{":1.2 ActionInvoked 1 read", ":1.2 NotificationClosed 1 2"})
	b.same("it is read and kept", fmt.Sprint(n.Unread, b.titles(), len(n.Actions)), "false [3 new letters] 0")
	b.ask(`{"do": "act", "id": %d, "rev": 0, "action": 1}`, id)
	b.same("once is enough", b.signals(), []string{})
}

func TestResident(t *testing.T) {
	b := makeKeeper(t)
	id := b.notify(mail, "Player", 0, "A song", "", []string{"next", "Next"}, hints{"resident": true}, 0)
	b.sent = nil
	b.ask(`{"do": "act", "id": %d, "action": 0}`, id)
	b.ask(`{"do": "act", "id": %d, "action": 0}`, id)
	b.same("it goes on answering", b.signals(), []string{":1.2 ActionInvoked 1 next", ":1.2 ActionInvoked 1 next"})
	b.same("for ever is half a minute", b.store.find(id).Wait, 30)
}

func TestReplacing(t *testing.T) {
	b := makeKeeper(t)
	first := b.notify(mail, "Mail", 0, "1 letter", "", nil, nil, -1)
	b.same("its own", b.notify(mail, "Mail", first, "2 letters", "", nil, nil, -1), first)
	b.same("is one and the same", b.titles(), []string{"2 letters"})
	b.same("told apart by", b.store.find(first).Rev, 1)
	if id := b.notify(boxed, "Mail", first, "Forged", "", nil, nil, -1); id == first || id == 0 {
		t.Errorf("a program in a sandbox has replaced another's: %d", id)
	}
	if id := b.notify(script, "Other", first, "Else", "", nil, nil, -1); id == first || id == 0 {
		t.Errorf("a program of another name has replaced it: %d", id)
	}
	b.same("as many as there were", len(b.store.list), 3)
	b.same("one of the same name does", b.notify(script, "Mail", first, "3 letters", "", nil, nil, -1), first)
	b.same("a number of a script's own", b.notify(script, "volume", 9993, "40 %", "", nil, nil, -1), 9993)
	b.same("again", b.notify(mail, "volume", 9993, "45 %", "", nil, nil, -1), 9993)
	b.same("one volume", len(b.store.list), 4)
}

func TestWithdrawn(t *testing.T) {
	b := makeKeeper(t)
	id := b.notify(mail, "Mail", 0, "A letter", "", []string{"default", "Open"}, nil, -1)
	b.notify(boxed, "Mail", 0, "Another", "", nil, nil, -1)
	b.sent = nil
	b.request(&dbus.Message{Member: "CloseNotification", Signature: "u", Sender: boxed, Body: []any{id}})
	b.same("not by a program in a sandbox", b.signals(), []string{})
	b.request(&dbus.Message{Member: "CloseNotification", Signature: "u", Sender: mail, Body: []any{id}})
	b.same("by itself", b.signals(), []string{":1.2 NotificationClosed 1 3"})
	// One that a program such as notify-send has sent, which ends at once.
	short := b.simple(mail, "Mail", "Short")
	b.keeper.left(mail)
	b.lines()
	b.request(&dbus.Message{Member: "CloseNotification", Signature: "u", Sender: script, Body: []any{short}})
	b.same("by another program outside a sandbox", b.gone(), []uint32{short})
	b.store.remove(b.store.find(short))
	b.same("it can still be read", fmt.Sprint(b.titles(), b.store.find(id).Unread, len(b.store.find(id).Actions)),
		"[Another A letter] true 0")
}

func TestWhoSentIt(t *testing.T) {
	b := makeKeeper(t)
	b.same("an app in a sandbox is known by its id", b.store.find(b.simple(boxed, "MGEM", "a")).App, "org.box.App-Two")
	b.same("another by its name", b.store.find(b.simple(mail, "Mail", "b")).program(), "Mail")
	b.same("or by its file", b.store.find(b.simple(mail, "", "c")).program(), "mailer")
	n := b.store.find(b.notify(away, "MGEM", 0, "d", "", []string{"default", "Open"}, nil, -1))
	b.same("one that has gone by nothing", n.Name+n.App, "")
	b.heard(signalled(dbus.Bus, "NameOwnerChanged", away, away, ""))
	b.same("and it answers no more", n.Sender, "")
}

func TestChoices(t *testing.T) {
	b := makeKeeper(t)
	b.asked(`{"do": "rules", "quiet": false, "programs": [{"name": "Mail", "show": "keep"},
		{"name": "org.box.App-Two", "show": "never"}, {"name": "Odd", "show": "x"}]}`)
	b.lines()
	b.simple(mail, "Mail", "kept")
	b.notify(mail, "Mail", 0, "kept too", "", nil, hints{"urgency": byte(2)}, -1)
	b.simple(mail, "Odd", "shown")
	b.sent = nil
	b.same("it gets a number", b.simple(boxed, "Mail", "nothing"), 4)
	b.same("and is told that this is over", b.signals(), []string{":1.3 NotificationClosed 4 1"})
	b.same("on the screen", b.comes(), []string{"shown"})
	b.same("in the list", b.titles(), []string{"shown", "kept too", "kept"})
}

func TestNotDisturbed(t *testing.T) {
	b := makeKeeper(t)
	b.asked(`{"do": "rules", "quiet": true}`)
	b.lines()
	b.simple(mail, "Mail", "a letter")
	b.sent = nil
	b.notify(mail, "Mail", 0, "a song", "", nil, hints{"transient": true}, -1)
	b.same("what would not be seen is over", len(b.signals()), 1)
	b.notify(mail, "Power", 0, "battery", "", nil, hints{"urgency": byte(2)}, -1)
	b.same("on the screen", b.comes(), []string{"battery"})
	b.same("in the list", b.titles(), []string{"battery", "a letter"})
	b.same("a critical one stays", b.store.list[0].Wait, 0)
}

func TestTransient(t *testing.T) {
	b := makeKeeper(t)
	b.lines()
	id := b.notify(mail, "Player", 0, "a song", "", nil, hints{"transient": byte(1)}, -1)
	b.same("it comes on the screen", b.comes(), []string{"a song"})
	b.same("and not in the bell", b.unread, 0)
	b.save()
	data, _ := os.ReadFile(b.store.path)
	if bytes.Contains(data, []byte("a song")) {
		t.Error("it is in the file")
	}
	b.sent = nil
	b.ask(`{"do": "over", "id": %d}`, id)
	b.same("its time is over", fmt.Sprint(b.signals(), b.titles()), "[:1.2 NotificationClosed 1 1] []")
	other := b.simple(mail, "Mail", "a letter")
	b.sent = nil
	b.ask(`{"do": "over", "id": %d}`, other)
	b.same("one that is kept goes on", fmt.Sprint(b.signals(), b.titles()), "[] [a letter]")
	for range 25 {
		b.clock = b.clock.Add(time.Second)
		b.notify(mail, "Player", 0, "a song", "", nil, hints{"transient": true}, -1)
	}
	b.same("the oldest make room", len(b.store.list), maxPassing+1)
}

func TestReadAndDelete(t *testing.T) {
	b := makeKeeper(t)
	one, two, three := b.simple(mail, "Mail", "1"), b.simple(mail, "Mail", "2"), b.simple(mail, "Mail", "3")
	b.sent = nil
	b.ask(`{"do": "read", "id": %d}`, one)
	b.same("reading closes nothing", b.signals(), []string{})
	b.ask(`{"do": "away", "id": %d}`, two)
	b.same("putting it away does", b.signals(), []string{":1.2 NotificationClosed 2 2"})
	b.ask(`{"do": "delete", "id": %d}`, two)
	b.ask(`{"do": "delete", "id": %d}`, three)
	b.same("and so does deleting", fmt.Sprint(b.signals(), b.titles()), "[:1.2 NotificationClosed 3 2] [1]")
	b.simple(mail, "Mail", "4")
	b.asked(`{"do": "readAll"}`)
	b.lines()
	b.same("all are read", b.unread, 0)
	for _, line := range []string{"", "x", "[]", "{}", `{"do": "delete"}`, `{"do": 5}`, `{"do": "format", "id": 1}`} {
		b.asked(line)
	}
	b.same("what is no wish does nothing", len(b.store.list), 2)
}

func TestFlood(t *testing.T) {
	b := makeKeeper(t)
	b.lines()
	kept := 0
	for i := range 1000 {
		if b.simple(boxed, fmt.Sprint("Name", i), "flood") != 0 {
			kept++
		}
	}
	b.same("of one app, whatever it calls itself", kept, 30)
	b.same("on the screen", len(b.comes()), 6)
	b.same("others are heard", b.simple(mail, "Mail", "a letter") != 0, true)
	kept = 0
	for i := range 1000 {
		if b.simple(script, fmt.Sprint("Name", i), "flood") != 0 {
			kept++
		}
	}
	b.same("of programs that change their names", kept, 100-31)
	b.clock = b.clock.Add(10 * time.Second)
	b.same("later it is heard again", b.simple(boxed, "", "calm") != 0, true)
	for range 500 {
		b.clock = b.clock.Add(time.Second)
		b.simple(boxed, "", "steady")
	}
	b.same("it keeps no more than its share", len(b.store.list), maxOfOne+100-31+1)
}

func TestCallsAreHeldWhileItIsAsked(t *testing.T) {
	b := makeKeeper(t)
	calls := b.calls
	for i := range 10 {
		b.heard(&dbus.Message{Type: dbus.MethodCall, Path: servicePath, Interface: serviceName, Member: "Notify",
			Serial: uint32(i + 1), Signature: notifySignature, Sender: mail,
			Body: []any{"Mail", uint32(0), "", fmt.Sprint(i), "", []string(nil), hints{}, int32(-1)}})
	}
	b.same("it is asked once", b.calls, calls+1)
	b.same("some wait", fmt.Sprint(b.held, len(b.store.list)), "4 0")
	b.heard(&dbus.Message{Type: dbus.MethodReturn, Answers: b.calls, Signature: "u", Body: []any{uint32(2)}})
	b.same("and come in their order", b.titles(), []string{"3", "2", "1", "0"})
	b.same("none waits", b.held, 0)
}

func TestOtherCalls(t *testing.T) {
	b := makeKeeper(t)
	for _, m := range []*dbus.Message{
		{Path: servicePath, Interface: serviceName, Member: "Format"},
		{Path: "/", Interface: serviceName, Member: "GetCapabilities"},
		{Path: servicePath, Interface: "a.b", Member: "GetCapabilities"},
		{Path: servicePath, Interface: serviceName, Member: "Notify", Signature: "s", Body: []any{"x"}},
		{Path: servicePath, Interface: serviceName, Member: "Notify"},
		{Path: servicePath, Interface: serviceName, Member: "CloseNotification", Signature: "s", Body: []any{"x"}},
	} {
		b.sent = nil
		m.Type, m.Serial, m.Sender = dbus.MethodCall, 3, mail
		b.heard(m)
		if len(b.sent) != 1 || b.sent[0].Type != dbus.Error {
			t.Errorf("%+v was not refused", m)
		}
	}
	b.sent = nil
	b.heard(&dbus.Message{Type: dbus.MethodCall, Serial: 3, Path: servicePath, Interface: serviceName,
		Member: "GetCapabilities"})
	if can := b.sent[0].Body[0].([]string); slices.Contains(can, "body-markup") || !slices.Contains(can, "actions") {
		t.Errorf("we say that we can do %q", can)
	}
	// Anybody can send a signal.
	b.simple(mail, "Mail", "a letter")
	b.heard(signalled(boxed, "NameLost", serviceName))
	b.heard(signalled(boxed, "NameOwnerChanged", mail, mail, ""))
	b.same("only the bus is believed", fmt.Sprint(b.serving, b.store.list[0].Sender), "true"+mail)
}

func TestANewStart(t *testing.T) {
	b := makeKeeper(t)
	b.notify(mail, "Mail", 0, "a letter", "", []string{"default", "Open"}, nil, -1)
	b.notify(boxed, "", 0, "urgent", "", nil, hints{"urgency": byte(2)}, -1)
	b.sent = nil
	b.again("one")
	b.same("nobody is told that it is closed", b.signals(), []string{})
	b.same("nothing is lost", b.titles(), []string{"urgent", "a letter"})
	b.same("a critical one is back", b.comes(), []string{"urgent"})
	b.keeper.left(boxed)
	b.again("one")
	b.same("also when its program has gone", b.comes(), []string{"urgent"})
	b.request(&dbus.Message{Member: "CloseNotification", Signature: "u", Sender: boxed, Body: []any{uint32(2)}})
	b.again("one")
	b.same("but not one that was taken back", b.comes(), []string{})
	b.same("numbers go on", b.simple(mail, "Mail", "another"), 3)
	b.ask(`{"do": "act", "id": 1, "action": 0}`)
	b.same("the program still answers", b.signals()[0], ":1.2 ActionInvoked 1 default")
	b.again("two")
	b.same("on another bus nobody does", fmt.Sprint(b.store.find(2).Sender == "", len(b.comes())), "true 0")

	b.simple(mail, "Mail", "before")
	calls := b.calls
	b.again("two")
	b.same("each is looked for", b.calls-calls, 2)
	b.heard(&dbus.Message{Type: dbus.Error, Answers: b.calls, ErrorName: "a.NameHasNoOwner"})
	b.same("one that ended meanwhile does not", b.store.list[0].Sender, "")
}

func TestAnotherProgramHasTheName(t *testing.T) {
	b := makeKeeper(t)
	b.simple(mail, "Mail", "a letter")
	b.heard(signalled(dbus.Bus, "NameLost", serviceName))
	b.write(b.store.path, "what the other wrote")
	b.lines()
	b.same("nothing is taken", b.simple(mail, "Mail", "b"), 0)
	b.asked(`{"do": "readAll"}`)
	b.tell()
	b.save()
	data, _ := os.ReadFile(b.store.path)
	b.same("nor said or written", string(data)+fmt.Sprint(b.lines()), "what the other wrote[]")
	b.heard(signalled(dbus.Bus, "NameAcquired", serviceName))
	b.same("until it is ours again", b.serving, true)
}

func TestTheFile(t *testing.T) {
	b := makeKeeper(t)
	b.notify(mail, "Mail", 0, "räksmörgås <&>", "text", []string{"a", "A"}, nil, -1)
	b.save()
	facts, err := os.Stat(b.store.path)
	if err != nil || facts.Mode().Perm() != 0o600 {
		t.Fatalf("%v, %v", facts.Mode(), err)
	}
	left, _ := os.ReadDir(filepath.Dir(b.store.path))
	b.same("nothing else is left there", len(left), 1)

	for _, one := range []struct {
		name   string
		damage func()
	}{
		{"cut off", func() { data, _ := os.ReadFile(b.store.path); b.write(b.store.path, string(data[:len(data)/2])) }},
		{"empty", func() { b.write(b.store.path, "") }},
		{"another", func() { b.write(b.store.path, `{"notices": 5}`) }},
		{"too large", func() { b.write(b.store.path, strings.Repeat(" ", maxFile)+"{}") }},
		{"a folder", func() { os.Remove(b.store.path); os.Mkdir(b.store.path, 0o700) }},
		{"a link", func() { os.Remove(b.store.path); os.Symlink("/etc/hostname", b.store.path) }},
	} {
		one.damage()
		s := store{path: b.store.path}
		if err := s.load("one", b.clock); !errors.Is(err, errDamaged) || len(s.list) != 0 {
			t.Errorf("%s: %v, %d", one.name, err, len(s.list))
		}
	}
	if err := (&store{path: "/nowhere/at/all"}).load("one", b.clock); err != nil {
		t.Errorf("no file: %v", err)
	}
}

func TestWhatIsInTheFileIsChecked(t *testing.T) {
	b := makeKeeper(t)
	b.write(b.store.path, `{"bus": "one", "last": 7, "notices": [null, {"id": 0}, {"id": 5, "title": "`+strings.Repeat("a", 5000)+`",
		"text": "a\u202eb", "picture": "../../x.png", "icon": "/etc/passwd", "wait": -5, "time": 99999999999999,
		"actions": [{"key": "a", "text": "A"}]}, {"id": 5}]}`)
	s := store{path: b.store.path}
	if err := s.load("one", b.clock); err != nil || len(s.list) != 1 {
		t.Fatalf("%v, %d", err, len(s.list))
	}
	n := s.list[0]
	b.same("all of it", fmt.Sprint(len([]rune(n.Title)), n.Text, n.Picture, n.Icon, n.Wait, n.Time == b.clock.UnixMilli(),
		len(n.Actions)),
		"200ab0 true 0")
}

func TestThirtyDays(t *testing.T) {
	b := makeKeeper(t)
	b.simple(mail, "Mail", "old")
	b.clock = b.clock.Add(maxAge - time.Hour)
	b.simple(mail, "Mail", "new")
	b.same("both are there", len(b.store.list), 2)
	b.clock = b.clock.Add(2 * time.Hour)
	b.sent = nil
	b.keeper.tidy()
	b.same("the old one is not", fmt.Sprint(b.titles(), b.signals()), "[new] [:1.2 NotificationClosed 1 1]")
	b.save()
	b.clock = b.clock.Add(maxAge)
	b.again("one")
	b.same("nor after a long time away", len(b.store.list), 0)
}

func TestSizeOfTheFile(t *testing.T) {
	b := makeKeeper(t)
	for i := range 700 {
		b.clock = b.clock.Add(time.Second)
		b.notify(mail, fmt.Sprint("Name", i%7), 0, "title", strings.Repeat("long text ", 1000), nil, nil, -1)
	}
	b.save()
	facts, _ := os.Stat(b.store.path)
	if facts.Size() > maxBytes || len(b.store.list) < 100 {
		t.Errorf("%d bytes for %d", facts.Size(), len(b.store.list))
	}
}

func TestPicturesOfNotices(t *testing.T) {
	b := makeKeeper(t)
	id := b.simple(mail, "Mail", "a letter")
	b.lines()
	name := strings.Repeat("a", 64) + "-48x48.png"
	b.picture(drawn{id: id, rev: 1, picture: name})
	b.same("not for another text", b.store.find(id).Picture, "")
	b.picture(drawn{id: id, picture: name, themed: true})
	b.same("it is told of and does not come anew", fmt.Sprint(b.store.find(id).Picture == name, b.lines()[0]["comes"]),
		"true false")
	b.keeper.tidy()
	b.same("it is in use", b.tidied[name], true)
}

// What the shell is told in a second stays far below what makes it end the helper.
func TestTheShellIsToldOnlySoMuch(t *testing.T) {
	b := makeKeeper(t)
	b.lines()
	heavy := strings.Repeat(`"`, maxText)
	keys := []string{}
	for range maxActions {
		keys = append(keys, strings.Repeat("\x01", maxKey), strings.Repeat(`"`, maxAction))
	}
	most := 0
	for i := range 40 {
		b.clock = b.clock.Add(tellPause)
		for one := range 30 {
			id := b.notify(script, fmt.Sprint("Name", i, one), 0, heavy, heavy+"<", keys, hints{"urgency": byte(2)}, -1)
			b.picture(drawn{id: id, picture: strings.Repeat("a", 64) + "-96x96.png"})
			b.request(&dbus.Message{Member: "CloseNotification", Signature: "u", Sender: script, Body: []any{id}})
			b.notify(script, fmt.Sprint("Name", i, one), id, heavy, heavy, keys, nil, -1)
		}
		b.tell()
		most = max(most, b.told.Len())
		b.told.Reset()
	}
	// Helper.qml has this number.
	if second := most * int(time.Second/tellPause); most == 0 || second > 2000000/4 {
		t.Errorf("%d letters in a second", second)
	}
}

func TestClosedOnce(t *testing.T) {
	b := makeKeeper(t)
	id := b.simple(mail, "Mail", "a letter")
	b.lines()
	for range 1000 {
		b.request(&dbus.Message{Member: "CloseNotification", Signature: "u", Sender: mail, Body: []any{id}})
	}
	b.same("the shell hears of it once", b.gone(), []uint32{id})
	b.unsaved = false
	b.request(&dbus.Message{Member: "CloseNotification", Signature: "u", Sender: mail, Body: []any{id}})
	b.same("and nothing is written again", b.unsaved, false)
}

func TestPutAway(t *testing.T) {
	b := makeKeeper(t)
	critical := hints{"urgency": byte(2)}
	id := b.notify(boxed, "", 0, "1", "", nil, critical, -1)
	b.notify(boxed, "", id, "2", "", nil, critical, -1)
	b.lines()
	b.ask(`{"do": "away", "id": %d, "rev": 0}`, id)
	b.same("also when another text came meanwhile", b.gone(), []uint32{id})
	for i := range 100 {
		b.clock = b.clock.Add(putAway / 2)
		b.same("it is taken", b.notify(boxed, fmt.Sprint("Name", i), id, fmt.Sprint(i), "", nil, critical, -1), id)
	}
	b.same("one that goes on does not come back", b.comes(), []string{})
	b.same("but is in the bell", b.unread, 1)
	b.request(&dbus.Message{Member: "CloseNotification", Signature: "u", Sender: boxed, Body: []any{id}})
	b.notify(boxed, "", id, "closed before", "", nil, critical, -1)
	b.same("nor when the program closes it itself", b.comes(), []string{})
	b.ask(`{"do": "delete", "id": %d, "rev": 0}`, id)
	b.simple(boxed, "", "another")
	b.same("others come", b.comes(), []string{"another"})
	b.clock = b.clock.Add(putAway + time.Second)
	b.notify(boxed, "", id, "later", "", nil, critical, -1)
	b.same("and later that one", b.comes(), []string{"later"})
	b.clock = b.clock.Add(putAway + time.Second)
	b.keeper.tidy()
	b.same("none is remembered", len(b.away), 0)
}

func TestOneThatCannotBeFoundIsNotShown(t *testing.T) {
	b := makeKeeper(t)
	b.lines()
	b.notify(away, "Mail", 0, "urgent", "", nil, hints{"urgency": byte(2)}, -1)
	b.same("it is kept", b.titles(), []string{"urgent"})
	b.same("and not shown", b.comes(), []string{})
	b.again("one")
	b.same("nor after a new start", b.comes(), []string{})
	// As notify-send does: it waits for the answer, and ends.
	b.simple(mail, "Mail", "a letter")
	b.keeper.left(mail)
	b.same("one that has gone after the answer is", b.comes(), []string{"a letter"})
}

func TestWhatTheShellHasAndWeHaveNot(t *testing.T) {
	b := makeKeeper(t)
	b.lines()
	b.asked(`{"do": "away", "id": 99, "rev": 3}`)
	b.same("it is taken off the screen", b.gone(), []uint32{99})
	b.asked(`{"do": "away"}`)
	b.same("no number is nothing", b.gone(), []uint32{})
}

func TestPicturesGoWithTheirNotice(t *testing.T) {
	b := makeKeeper(t)
	face, icon := strings.Repeat("a", 64)+"-48x48.png", strings.Repeat("b", 64)+"-48x48.png"
	one, two := b.simple(mail, "Mail", "1"), b.simple(mail, "Mail", "2")
	b.picture(drawn{id: one, picture: face})
	b.picture(drawn{id: two, picture: face})
	b.ask(`{"do": "delete", "id": %d}`, one)
	b.same("not as long as another has it", b.dropped, []string{})
	b.notify(mail, "Mail", two, "2", "", nil, nil, -1)
	b.same("with the last", b.dropped, []string{face})
	b.picture(drawn{id: two, picture: face})
	b.same("nor is one kept that comes too late", b.dropped, []string{face, face})
	three := b.simple(mail, "Mail", "3")
	b.picture(drawn{id: three, picture: icon, themed: true})
	b.ask(`{"do": "delete", "id": %d}`, three)
	b.same("an icon is of nobody", b.dropped, []string{face, face})
}

func TestWhatWasLeftHalfWritten(t *testing.T) {
	b := makeKeeper(t)
	b.simple(mail, "Mail", "a letter")
	b.save()
	folder := filepath.Dir(b.store.path)
	b.write(filepath.Join(folder, ".notices.json-123.part"), "a letter")
	b.write(filepath.Join(folder, ".other.json-123.part"), "x")
	b.again("one")
	left, _ := os.ReadDir(folder)
	b.same("only that of others is there", fmt.Sprint(len(left), left[0].Name()), "2.other.json-123.part")
}

// The desktop portal of GTK sends for apps in a sandbox: it gives no name, and the id of the app as
// its desktop entry.
func TestThePortal(t *testing.T) {
	b := makeKeeper(t)
	app := "org.example." + strings.Repeat("a", 60)
	b.ask(`{"do": "rules", "programs": [{"name": "%s", "show": "never"}]}`, app)
	b.lines()
	b.notify(mail, "", 0, "refused", "", nil, hints{"desktop-entry": app, "urgency": byte(2)}, -1)
	b.same("a choice for the app counts", fmt.Sprint(b.comes(), b.titles()), "[] []")
	b.notify(mail, "", 0, "of another", "", nil, hints{"desktop-entry": "org.b"}, -1)
	b.same("and not for others", b.comes(), []string{"of another"})

	b.ask(`{"do": "rules"}`)
	b.notify(mail, "", 0, "kept", "", nil, hints{"desktop-entry": app}, -1)
	b.again("one")
	b.same("its id is whole when read from the file", b.store.list[0].Name, app)
}
