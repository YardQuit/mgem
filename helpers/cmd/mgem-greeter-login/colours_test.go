// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"encoding/json"
	"fmt"
	"io"
	"net"
	"os"
	"path/filepath"
	"reflect"
	"strconv"
	"strings"
	"testing"
	"time"

	"mgem/helpers/internal/dbus"
	"mgem/helpers/internal/dbus/bustest"
)

// numbers returns a list of numbers as encoding/json reads them.
func numbers(list ...uint64) []any {
	var found []any
	for _, one := range list {
		found = append(found, json.Number(strconv.FormatUint(one, 10)))
	}
	return found
}

// keeps puts a made-up AccountsService on a bus in the place of the system's. It has for each account a value, with its
// type before it, refuses for those without one, and says nothing at all for one whose type is "silent".
func keeps(t *testing.T, kept map[uint32][]any) {
	t.Helper()
	bus := bustest.Start(t)
	t.Setenv("DBUS_SYSTEM_BUS_ADDRESS", os.Getenv("DBUS_SESSION_BUS_ADDRESS"))
	if _, err := bus.Request(&dbus.Message{Destination: dbus.Bus, Path: "/org/freedesktop/DBus", Interface: dbus.Bus,
		Member: "RequestName", Body: []any{"org.freedesktop.Accounts", uint32(4)}}); err != nil {
		t.Fatal(err)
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
			if m.Member == "FindUserById" {
				asked, _ := m.Plain()
				bus.Send(m.Reply(dbus.ObjectPath(fmt.Sprintf("/user/%v", asked[0]))))
				continue
			}
			var uid uint32
			fmt.Sscanf(string(m.Path), "/user/%d", &uid)
			value, there := kept[uid]
			if !there || !reflect.DeepEqual(m.Body, []any{"org.mgem.LoginScreen", "Colours"}) {
				bus.Send(m.Refuse("org.freedesktop.DBus.Error.InvalidArgs", "No such interface"))
				continue
			}
			if value[0] == "silent" {
				continue
			}
			body, err := dbus.Arguments("v", []any{value})
			if err != nil {
				t.Error(err)
				return
			}
			bus.Send(m.Reply(body...))
		}
	}()
}

const form = "(uuuuuuuu)"

func TestColours(t *testing.T) {
	good := func(uid uint64) []any { return []any{form, numbers(uid, 1, 2, 3, 4, 5, 6, 0xffffff)} }
	wrong := map[string][]any{
		"none":                     {form, numbers(0, 0, 0, 0, 0, 0, 0, 0)},
		"another's":                {form, numbers(1001, 1, 2, 3, 4, 5, 6, 7)},
		"no colour":                {form, numbers(1002, 1, 2, 3, 4, 5, 6, 0x1000000)},
		"far too large":            {form, numbers(1002, 0xffffffff, 2, 3, 4, 5, 6, 7)},
		"too few":                  {"(uuuuuuu)", numbers(1002, 1, 2, 3, 4, 5, 6)},
		"too many":                 {"(uuuuuuuuu)", numbers(1002, 1, 2, 3, 4, 5, 6, 7, 8)},
		"a list without an end":    {"au", numbers(make([]uint64, 5000)...)},
		"an empty list":            {"au", []any{}},
		"text":                     {"s", "/etc/shadow"},
		"text among them":          {"(uuusuuuu)", append(append(numbers(1002, 1, 2), "#fafafa"), numbers(4, 5, 6, 7)...)},
		"large numbers among them": {"(uuuuuuut)", numbers(1002, 1, 2, 3, 4, 5, 6, 7)},
		"another's in large":       {"(tuuuuuuu)", numbers(1002, 1, 2, 3, 4, 5, 6, 7)},
	}
	for name, value := range wrong {
		t.Run(name, func(t *testing.T) {
			keeps(t, map[uint32][]any{1001: good(1001), 1002: value, 1004: good(1004)})
			found, err := colours([]account{{uid: 1001}, {uid: 1002}, {uid: 1003}, {uid: 1004}}, 5*time.Second)
			want := []uint32{1, 2, 3, 4, 5, 6, 0xffffff}
			if !reflect.DeepEqual(found, []coloured{{1, want}, {4, want}}) || err != nil {
				t.Error(found, err)
			}
		})
	}
}

// The login screen does not wait for what does not come, and has what came before.
func TestColoursThatDoNotCome(t *testing.T) {
	t.Setenv("DBUS_SYSTEM_BUS_ADDRESS", "unix:path=/nonexistent")
	if found, err := colours([]account{{uid: 1001}}, time.Second); found == nil || len(found) != 0 || err == nil {
		t.Error("without a bus:", found, err)
	}
	if found, err := colours(nil, time.Second); found == nil || err != nil {
		t.Error("without people:", found, err)
	}
	keeps(t, map[uint32][]any{1001: {form, numbers(1001, 1, 2, 3, 4, 5, 6, 7)}, 1002: {"silent"}})
	begun := time.Now()
	found, err := colours([]account{{uid: 1001}, {uid: 1002}, {uid: 1001}}, 400*time.Millisecond)
	if len(found) != 1 || err == nil || time.Since(begun) > 2*time.Second {
		t.Error("a service that says nothing:", found, err, time.Since(begun))
	}
	bustest.Start(t)
	t.Setenv("DBUS_SYSTEM_BUS_ADDRESS", os.Getenv("DBUS_SESSION_BUS_ADDRESS"))
	if found, err := colours([]account{{uid: 1001}}, time.Second); len(found) != 0 || err == nil {
		t.Error("without AccountsService:", found, err)
	}
}

// late puts a bus in the place of the system's that passes on each answer of the real one only after a while.
func late(t *testing.T, delay time.Duration) {
	t.Helper()
	behind := strings.TrimPrefix(os.Getenv("DBUS_SYSTEM_BUS_ADDRESS"), "unix:path=")
	path := filepath.Join(t.TempDir(), "late")
	listener, err := net.Listen("unix", path)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { listener.Close() })
	t.Setenv("DBUS_SYSTEM_BUS_ADDRESS", "unix:path="+path)
	go func() {
		asking, err := listener.Accept()
		if err != nil {
			return
		}
		defer asking.Close()
		bus, err := net.Dial("unix", behind)
		if err != nil {
			return
		}
		defer bus.Close()
		go io.Copy(bus, asking)
		answer := make([]byte, 4096)
		for {
			n, err := bus.Read(answer)
			if err != nil {
				return
			}
			time.Sleep(delay)
			if _, err := asking.Write(answer[:n]); err != nil {
				return
			}
		}
	}()
}

// However many steps there are, and logging in on the bus is one, they have the time together.
func TestColoursThatComeLate(t *testing.T) {
	people := []account{{uid: 1001}}
	kept := map[uint32][]any{1001: {form, numbers(1001, 1, 2, 3, 4, 5, 6, 7)}}
	keeps(t, kept)
	late(t, 10*time.Millisecond)
	if found, err := colours(people, 5*time.Second); len(found) != 1 || err != nil {
		t.Error("a little late:", found, err)
	}
	keeps(t, kept)
	late(t, 700*time.Millisecond)
	begun := time.Now()
	found, err := colours(people, time.Second)
	if took := time.Since(begun); len(found) != 0 || err == nil || took > 1500*time.Millisecond {
		t.Error("each answer just in time:", found, err, took)
	}
}

// The window gets them by the numbers of the people, before anything else is shown, and no login name with them.
func TestColoursAreShown(t *testing.T) {
	out := &strings.Builder{}
	d := desk{people: []account{{uid: 1001, name: "anna", shown: "Anna Lind"}}, colours: []coloured{{1, []uint32{7}}},
		kept: t.TempDir() + "/last.json", out: json.NewEncoder(out)}
	d.begin()
	if !strings.Contains(out.String(), `"colours":[{"id":1,"numbers":[7]}]`) || strings.Contains(out.String(), "anna") {
		t.Error(out)
	}
}
