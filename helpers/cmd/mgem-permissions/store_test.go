// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"bufio"
	"encoding/json"
	"errors"
	"io"
	"reflect"
	"strings"
	"sync"
	"testing"
	"time"

	"mgem/helpers/internal/dbus"
	"mgem/helpers/internal/dbus/bustest"
	"mgem/helpers/internal/permissions"
)

// made is a made-up store, which answers as the real one does: what there is by table, entry and program.
type made struct {
	lock   sync.Mutex
	bus    *dbus.Conn
	tables map[string]map[string]map[string][]string
	// broken has every call fail.
	broken bool
	// answers has another answer for a method, as a damaged store could give one.
	answers map[string][]any
}

func newMade(t *testing.T) *made {
	t.Helper()
	return newMadeOn(t, bustest.Start(t))
}

// newMadeOn has a connection to a bus be the store.
func newMadeOn(t *testing.T, bus *dbus.Conn) *made {
	t.Helper()
	m := &made{bus: bus, tables: map[string]map[string]map[string][]string{}}
	if _, err := m.bus.Request(&dbus.Message{Destination: dbus.Bus, Path: "/org/freedesktop/DBus", Interface: dbus.Bus,
		Member: "RequestName", Body: []any{permissions.Name, uint32(0)}}); err != nil {
		t.Fatal(err)
	}
	go func() {
		for {
			call, err := m.bus.Read()
			if err != nil {
				return
			}
			if call.Type == dbus.MethodCall {
				m.bus.Send(m.answer(call))
			}
		}
	}()
	return m
}

func (m *made) put(table, entry, program string, words ...string) {
	m.lock.Lock()
	defer m.lock.Unlock()
	if m.tables[table] == nil {
		m.tables[table] = map[string]map[string][]string{}
	}
	if m.tables[table][entry] == nil {
		m.tables[table][entry] = map[string][]string{}
	}
	m.tables[table][entry][program] = words
}

func (m *made) of(table, entry, program string) []string {
	m.lock.Lock()
	defer m.lock.Unlock()
	return m.tables[table][entry][program]
}

func (m *made) answer(call *dbus.Message) *dbus.Message {
	text := func(at int) string { return call.Body[at].(string) }
	if call.Member == "SetPermission" {
		m.put(text(0), text(2), text(3), call.Body[4].([]string)...)
		return call.Reply()
	}
	m.lock.Lock()
	defer m.lock.Unlock()
	missing := call.Refuse("org.freedesktop.portal.Error.NotFound", "No entry")
	if m.broken {
		return call.Refuse("org.freedesktop.portal.Error.Failed", "made to fail")
	}
	if body, there := m.answers[call.Member]; there {
		return call.Reply(body...)
	}
	table := m.tables[text(0)]
	if call.Member == "List" {
		names := []string{}
		for name := range table {
			names = append(names, name)
		}
		return call.Reply(names)
	}
	programs, there := table[text(1)]
	if !there {
		return missing
	}
	switch call.Member {
	case "Lookup":
		plain := map[string]any{}
		for program, words := range programs {
			list := []any{}
			for _, word := range words {
				list = append(list, word)
			}
			plain[program] = list
		}
		body, err := dbus.Arguments("a{sas}v", []any{plain, []any{"y", json.Number("0")}})
		if err != nil {
			return call.Refuse("org.freedesktop.DBus.Error.Failed", err.Error())
		}
		return call.Reply(body...)
	case "GetPermission":
		if words, there := programs[text(2)]; there {
			return call.Reply(words)
		}
		return missing
	case "DeletePermission":
		if _, there := programs[text(2)]; !there {
			return missing
		}
		delete(programs, text(2))
		return call.Reply()
	}
	return call.Refuse("org.freedesktop.DBus.Error.UnknownMethod", call.Member)
}

func TestList(t *testing.T) {
	m := newMade(t)
	if got, err := list(); err != nil || got == nil || len(got) != 0 {
		t.Fatalf("an empty store: %+v, %v", got, err)
	}
	m.put("screenshot", "screenshot", "org.a.B", "yes")
	m.put("screenshot", "screenshot", "", "ask")
	m.put("devices", "camera", "org.a.B", "no")
	m.put("devices", "microphone", "org.a.C", "no")
	m.put("screencast", "one", "org.a.B", "yes")
	m.put("screencast", "two", "org.a.B", "yes")
	m.put("location", "location", "a\n<b>", "NONE", "0")
	m.put("notifications", "notification", "org.a.D", "yes")
	m.put("documents", "1234", "org.a.D", "read")
	got, err := list()
	text, _ := json.Marshal(got)
	want := `[{"id":"","leaves":[{"kind":"screenshot","value":"ask","choices":["yes","no","ask"]}]},` +
		`{"id":"a\n\u003cb\u003e","leaves":[{"kind":"location","value":"no","choices":["yes","no","ask"]}]},` +
		`{"id":"org.a.B","leaves":[{"kind":"screenshot","value":"yes","choices":["yes","no","ask"]},` +
		`{"kind":"sharing","value":"yes","choices":["yes","ask"]},{"kind":"camera","value":"no","choices":["yes","no","ask"]}]}]`
	if err != nil || string(text) != want {
		t.Errorf("got %s, %v", text, err)
	}
	m.lock.Lock()
	m.broken = true
	m.lock.Unlock()
	if _, err := list(); err == nil {
		t.Error("a store that fails has nothing wrong")
	}
}

func TestSet(t *testing.T) {
	m := newMade(t)
	m.put("screencast", "one", "org.a.B", "yes")
	m.put("screencast", "two", "org.a.B", "yes")
	m.put("screencast", "three", "org.a.C", "yes")
	m.put("location", "location", "org.a.B", "CITY", "7")
	for _, words := range []string{"camera no org.a.B", "camera yes ", "sharing ask org.a.B", "location ask org.a.B",
		"location ask org.a.Nobody", "location no org.a.C", "sharing yes org.a.New"} {
		if err := run(append([]string{"set"}, strings.SplitN(words, " ", 3)...), nil, nil); err != nil {
			t.Errorf("%s: %v", words, err)
		}
	}
	for _, one := range []struct {
		table, entry, program string
		want                  []string
	}{
		{"devices", "camera", "org.a.B", []string{"no"}}, {"devices", "camera", "", []string{"yes"}},
		{"screencast", "one", "org.a.B", nil}, {"screencast", "two", "org.a.B", nil},
		{"screencast", "three", "org.a.C", []string{"yes"}}, {"location", "location", "org.a.B", nil},
		{"location", "location", "org.a.C", []string{"NONE", "0"}},
	} {
		if got := m.of(one.table, one.entry, one.program); !reflect.DeepEqual(got, one.want) {
			t.Errorf("%s %s of %q is %q", one.table, one.entry, one.program, got)
		}
	}
}

func TestFollow(t *testing.T) {
	m := newMade(t)
	in, closing := io.Pipe()
	out, writes := io.Pipe()
	ended := make(chan error, 1)
	go func() {
		err := follow(in, json.NewEncoder(writes))
		writes.Close()
		ended <- err
	}()
	said := bufio.NewScanner(out)
	if !said.Scan() || said.Text() != "[]" {
		t.Fatalf("got %q", said.Text())
	}
	m.put("devices", "camera", "org.a.B", "yes")
	m.changed(t)
	if !said.Scan() || !strings.Contains(said.Text(), "org.a.B") {
		t.Fatalf("got %q after a change", said.Text())
	}
	closing.Close()
	select {
	case err := <-ended:
		if err != nil {
			t.Error(err)
		}
	case <-time.After(5 * time.Second):
		t.Error("it goes on when its input has ended")
	}
}

func TestWithoutAStore(t *testing.T) {
	bustest.Start(t)
	if err := follow(blocked{}, json.NewEncoder(io.Discard)); err == nil {
		t.Error("nothing is said when there is no store")
	}
}

// blocked is an input on which nothing comes.
type blocked struct{}

func (blocked) Read([]byte) (int, error) {
	time.Sleep(10 * time.Second)
	return 0, errors.New("over")
}

// A store that answers with something else has nothing said about it that is not so.
func TestADamagedStore(t *testing.T) {
	for name, answers := range map[string]map[string][]any{
		"no lookup":       {"Lookup": {"text"}},
		"an empty lookup": {"Lookup": nil},
		"no list":         {"List": {uint32(1)}},
	} {
		m := newMade(t)
		m.put("screenshot", "screenshot", "org.a.B", "yes")
		m.lock.Lock()
		m.answers = answers
		m.lock.Unlock()
		if got, err := list(); err == nil {
			t.Errorf("%s: %+v", name, got)
		}
	}
	m := newMade(t)
	m.lock.Lock()
	m.answers = map[string][]any{"GetPermission": {true}}
	m.lock.Unlock()
	if err := set("camera", no, "org.a.B"); err == nil || m.of("devices", "camera", "org.a.B") != nil {
		t.Errorf("set gave %v", err)
	}
	// Entries that the portal never writes are left out, and the others stay.
	m = newMade(t)
	m.put("devices", "camera", "org.a.None")
	m.put("devices", "camera", "org.a.Odd", "", "yes")
	m.put("devices", "camera", "org.a.B", "yes")
	if got, err := list(); err != nil || len(got) != 1 || got[0].ID != "org.a.B" {
		t.Errorf("got %+v, %v", got, err)
	}
}

// changed tells that something in the store is another now.
func (m *made) changed(t *testing.T) {
	t.Helper()
	if err := m.bus.Send(&dbus.Message{Type: dbus.Signal, Path: "/org/freedesktop/impl/portal/PermissionStore",
		Interface: permissions.Name, Member: "Changed"}); err != nil {
		t.Fatal(err)
	}
}

// The store ends while it is followed, and another one takes its place.
func TestTheStoreEnds(t *testing.T) {
	first := newMade(t)
	other, err := dbus.Session()
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { other.Close() })
	first.put("devices", "camera", "org.a.B", "yes")
	in, closing := io.Pipe()
	out, writes := io.Pipe()
	ended := make(chan error, 1)
	go func() {
		err := follow(in, json.NewEncoder(writes))
		writes.Close()
		ended <- err
	}()
	said := bufio.NewScanner(out)
	if !said.Scan() || !strings.Contains(said.Text(), "org.a.B") {
		t.Fatalf("got %q", said.Text())
	}
	first.bus.Close()
	select {
	case err := <-ended:
		t.Fatalf("it ends with the store: %v", err)
	case <-time.After(300 * time.Millisecond):
	}
	if err := set("camera", no, "org.a.B"); err == nil {
		t.Error("something was set without a store")
	}
	second := newMadeOn(t, other)
	second.put("devices", "camera", "org.a.C", "no")
	second.changed(t)
	if !said.Scan() || !strings.Contains(said.Text(), "org.a.C") || strings.Contains(said.Text(), "org.a.B") {
		t.Errorf("got %q from the other store", said.Text())
	}
	// One that fails from now on is told of, by the end.
	second.lock.Lock()
	second.broken = true
	second.lock.Unlock()
	second.changed(t)
	select {
	case err := <-ended:
		if err == nil {
			t.Error("nothing is wrong with a store that fails")
		}
	case <-time.After(5 * time.Second):
		t.Error("it goes on with a store that fails")
	}
	closing.Close()
}
