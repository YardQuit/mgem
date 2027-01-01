// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"bufio"
	"cmp"
	"os/exec"
	"path/filepath"
	"slices"
	"strings"
	"sync"
	"testing"

	"mgem/helpers/internal/dbus"
	"mgem/helpers/internal/desktop"
	"mgem/helpers/internal/permissions"
)

const chat = "org.mgem.MadeUp.Chat"

// privateBus starts a bus of the test's own and makes it the session's.
func privateBus(t *testing.T) {
	t.Helper()
	daemon, err := exec.LookPath("dbus-daemon")
	if err != nil {
		t.Fatal("these tests need dbus-daemon: ", err)
	}
	socket := filepath.Join(t.TempDir(), "bus")
	command := exec.Command(daemon, "--session", "--nofork", "--print-address", "--address=unix:path="+socket)
	address, err := command.StdoutPipe()
	if err != nil {
		t.Fatal(err)
	}
	if err := command.Start(); err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { command.Process.Kill(); command.Wait() })
	if _, err := bufio.NewReader(address).ReadString('\n'); err != nil {
		t.Fatal(err)
	}
	t.Setenv("DBUS_SESSION_BUS_ADDRESS", "unix:path="+socket)
}

// store is a made-up store of the portal's permissions, which answers as the real one does.
type store struct {
	mutex  sync.Mutex
	values map[string]string
	// refuses has the methods that fail.
	refuses map[string]bool
	// set is called as a permission is stored, or nil.
	set func()
}

func (s *store) onSet(set func()) {
	s.mutex.Lock()
	defer s.mutex.Unlock()
	s.set = set
}

// keep puts a made-up store on a private bus, with these permissions by ID.
func keep(t *testing.T, values map[string]string, refuses ...string) *store {
	t.Helper()
	privateBus(t)
	bus, err := dbus.Session()
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { bus.Close() })
	if _, err := bus.Request(&dbus.Message{Destination: dbus.Bus, Path: "/org/freedesktop/DBus", Interface: dbus.Bus,
		Member: "RequestName", Body: []any{permissions.Name, uint32(0)}}); err != nil {
		t.Fatal(err)
	}
	s := &store{values: values, refuses: map[string]bool{}}
	for _, one := range refuses {
		s.refuses[one] = true
	}
	go func() {
		for {
			m, err := bus.Read()
			if err != nil {
				return
			}
			if m.Type == dbus.MethodCall {
				bus.Send(s.answer(m))
			}
		}
	}()
	return s
}

func (s *store) answer(m *dbus.Message) *dbus.Message {
	s.mutex.Lock()
	defer s.mutex.Unlock()
	switch {
	case s.refuses[m.Member]:
		return m.Refuse("org.freedesktop.DBus.Error.Failed", "made to fail")
	case m.Member == "GetPermission" && m.Signature == "sss" && m.Body[0] == table && m.Body[1] == table:
		value, there := s.values[m.Body[2].(string)]
		if !there {
			return m.Refuse("org.freedesktop.portal.Error.NotFound", "No entry")
		}
		return m.Reply([]string{value})
	case m.Member == "SetPermission" && m.Signature == "sbssas" && m.Body[0] == table && m.Body[1] == true &&
		m.Body[2] == table && len(m.Body[4].([]string)) == 1:
		s.values[m.Body[3].(string)] = m.Body[4].([]string)[0]
		if s.set != nil {
			s.set()
		}
		return m.Reply()
	}
	return m.Refuse("org.freedesktop.DBus.Error.InvalidArgs", "not as the store takes it")
}

func (s *store) refuse(member string, whether bool) {
	s.mutex.Lock()
	defer s.mutex.Unlock()
	s.refuses[member] = whether
}

func (s *store) put(id, value string) {
	s.mutex.Lock()
	defer s.mutex.Unlock()
	s.values[id] = value
}

func (s *store) of(id string) string {
	s.mutex.Lock()
	defer s.mutex.Unlock()
	return s.values[id]
}

// flatpak writes an autostart file as the portal does for a Flatpak.
func flatpak(t *testing.T, f folders, id string) (string, string) {
	t.Helper()
	path := filepath.Join(f.autostart[0], id+".desktop")
	return path, write(t, path, "Chat", "X-XDP-Autostart="+id, "X-Flatpak="+id)
}

func portal(t *testing.T, f folders) []string {
	t.Helper()
	var said []string
	for _, one := range list(t, f) {
		said = append(said, one.Portal)
	}
	return said
}

func TestAppID(t *testing.T) {
	for _, one := range []struct{ stem, keys, want string }{
		{chat, "X-Flatpak=" + chat, chat},
		{chat, "X-XDP-Autostart=" + chat, ""},
		{chat + ".helper", "X-Flatpak=" + chat, chat},
		{"other", "X-Flatpak=" + chat, ""},
		{chat + "extra", "X-Flatpak=" + chat, ""},
		{"chat", "X-Flatpak=chat", ""},
		{"a.b", "X-Flatpak=a.b", ""},
		{"a.b.c d", "X-Flatpak=a.b.c d", ""},
		{"a.b.c/..", "X-Flatpak=a.b.c/..", ""},
		{"a.b." + strings.Repeat("c", 300), "X-Flatpak=a.b." + strings.Repeat("c", 300), ""},
		{chat, "X-Flatpak=org.other.App\nX-XDP-Autostart=" + chat, ""},
		{chat, "Exec=flatpak run " + chat, ""},
	} {
		if got := appID(one.stem, desktop.Parse(desktop.Group+"\n"+one.keys+"\n")); got != one.want {
			t.Errorf("%q with %q: %q, not %q", one.stem, one.keys, got, one.want)
		}
	}
}

func TestOffHasAFlatpakAsk(t *testing.T) {
	for _, before := range []string{"", "yes", "ask", "no"} {
		t.Run("was "+cmp.Or(before, "unset"), func(t *testing.T) {
			f, _ := made(t)
			values := map[string]string{}
			if before != "" {
				values[chat] = before
			}
			s := keep(t, values)
			path, original := flatpak(t, f, chat)
			if err := f.off(chat + ".desktop"); err != nil {
				t.Fatal(err)
			}
			want := "ask"
			if before == "no" {
				want = "no"
			}
			if got := s.of(chat); got != want {
				t.Errorf("off stored %q, not %q", got, want)
			}
			said := []string{""}
			if before == "no" {
				said = []string{"forbidden"}
			}
			if got := portal(t, f); !slices.Equal(got, said) {
				t.Errorf("off says %q, not %q", got, said)
			}
			if err := f.on(chat + ".desktop"); err != nil {
				t.Fatal(err)
			}
			back := "yes"
			if before == "ask" {
				back = "ask"
			}
			if got := s.of(chat); got != back {
				t.Errorf("on left %q, not %q", got, back)
			}
			if got := text(t, path); got != original {
				t.Errorf("the file came back as\n%s", got)
			}
		})
	}
}

// Another program's permission is never touched, whatever a file says.
func TestAFileSpeaksForItselfOnly(t *testing.T) {
	f, _ := made(t)
	s := keep(t, map[string]string{chat: "yes"})
	write(t, filepath.Join(f.autostart[0], "mine.desktop"), "Mine", "X-Flatpak="+chat)
	if err := f.off("mine.desktop"); err != nil {
		t.Fatal(err)
	}
	if got := s.of(chat); got != "yes" {
		t.Errorf("stored %q", got)
	}
}

func TestOneOfTwoFilesOfAFlatpakIsStillOff(t *testing.T) {
	f, _ := made(t)
	s := keep(t, map[string]string{})
	flatpak(t, f, chat)
	write(t, filepath.Join(f.autostart[0], chat+".helper.desktop"), "Helper", "X-Flatpak="+chat)
	for _, one := range []string{chat + ".desktop", chat + ".helper.desktop"} {
		if err := f.off(one); err != nil {
			t.Fatal(err)
		}
	}
	if err := f.on(chat + ".desktop"); err != nil {
		t.Fatal(err)
	}
	if got := s.of(chat); got != "ask" {
		t.Errorf("with one still off: %q", got)
	}
}

// The computer's file alone, which off covers with a file of the person's own.
func TestOffOfASystemFlatpak(t *testing.T) {
	f, _ := made(t)
	s := keep(t, map[string]string{chat: "ask"})
	write(t, filepath.Join(f.autostart[1], chat+".desktop"), "Chat", "X-Flatpak="+chat)
	if err := f.off(chat + ".desktop"); err != nil {
		t.Fatal(err)
	}
	if err := f.on(chat + ".desktop"); err != nil {
		t.Fatal(err)
	}
	if got := s.of(chat); got != "ask" || desktop.Exists(filepath.Join(f.autostart[0], chat+".desktop")) {
		t.Errorf("on left %q and a file of the person's own: %v", got, got)
	}
}

func TestAddLeavesANo(t *testing.T) {
	f, _ := made(t)
	kept := keep(t, map[string]string{chat: "no"})
	write(t, filepath.Join(f.applications[1], chat+".desktop"), "Chat", "X-Flatpak="+chat)
	err := f.add(chat)
	if err == nil || !strings.Contains(err.Error(), "under Permissions") {
		t.Errorf("add of one that is not listed says %v", err)
	}
	if desktop.Exists(filepath.Join(f.autostart[0], chat+".desktop")) || kept.of(chat) != "no" {
		t.Errorf("a file was written, or %q was stored", kept.of(chat))
	}
	flatpak(t, f, chat)
	if err := f.off(chat + ".desktop"); err != nil {
		t.Fatal(err)
	}
	err = f.add(chat)
	if err == nil || !strings.Contains(err.Error(), "On on the page allows it") {
		t.Errorf("add of one that is off says %v", err)
	}
	if got := state(t, f); !slices.Equal(got, []string{chat + ":off"}) || kept.of(chat) != "no" {
		t.Errorf("add left %q and %q", got, kept.of(chat))
	}
}

func TestAllowingThatCannotBeStored(t *testing.T) {
	f, _ := made(t)
	keep(t, map[string]string{chat: "no"}, "SetPermission")
	flatpak(t, f, chat)
	f.off(chat + ".desktop")
	err := f.on(chat + ".desktop")
	if err == nil || !strings.Contains(err.Error(), "Chat is on, but may still not run") {
		t.Errorf("%v", err)
	}
	if got := state(t, f); !slices.Equal(got, []string{chat + ":on"}) {
		t.Errorf("state %q", got)
	}
}

// An "ask" that this program did not store stays, and one that the person had comes back.
func TestOnLeavesAnAskThatIsNotItsOwn(t *testing.T) {
	for name, one := range map[string]func(t *testing.T, f folders, s *store){
		"the store was silent at off": func(t *testing.T, f folders, s *store) {
			flatpak(t, f, chat)
			s.refuse("GetPermission", true)
			f.off(chat + ".desktop")
			s.refuse("GetPermission", false)
			s.put(chat, "ask")
		},
		"off by hand": func(t *testing.T, f folders, s *store) {
			write(t, filepath.Join(f.autostart[0], chat+".desktop"), "Chat", "X-Flatpak="+chat, "Hidden=true")
			s.put(chat, "ask")
		},
		"no since off": func(t *testing.T, f folders, s *store) {
			flatpak(t, f, chat)
			s.put(chat, "ask")
			if err := f.off(chat + ".desktop"); err != nil {
				t.Fatal(err)
			}
			s.put(chat, "no")
		},
	} {
		t.Run(name, func(t *testing.T) {
			f, _ := made(t)
			s := keep(t, map[string]string{})
			one(t, f, s)
			if err := f.on(chat + ".desktop"); err != nil {
				t.Fatal(err)
			}
			if got := s.of(chat); got != "ask" {
				t.Errorf("on left %q", got)
			}
		})
	}
}

func TestOffAgainTriesAgain(t *testing.T) {
	for name, silent := range map[string]bool{"after a silent store": true, "one switched off by hand": false} {
		t.Run(name, func(t *testing.T) {
			f, _ := made(t)
			s := keep(t, map[string]string{chat: "yes"})
			path, _ := flatpak(t, f, chat)
			if silent {
				s.refuse("GetPermission", true)
				if err := f.off(chat + ".desktop"); err == nil {
					t.Error("off says nothing")
				}
				s.refuse("GetPermission", false)
			} else {
				write(t, path, "Chat", "X-Flatpak="+chat, "Hidden=true")
			}
			if got := portal(t, f); !slices.Equal(got, []string{"open"}) {
				t.Errorf("the list says %q", got)
			}
			if err := f.off(chat + ".desktop"); err != nil {
				t.Fatal(err)
			}
			if got := portal(t, f); s.of(chat) != "ask" || !slices.Equal(got, []string{""}) {
				t.Errorf("stored %q, the list says %q", s.of(chat), got)
			}
			if err := f.on(chat + ".desktop"); err != nil {
				t.Fatal(err)
			}
			if got := s.of(chat); got != "yes" {
				t.Errorf("on left %q", got)
			}
		})
	}
}

// The portal asks no program outside Flatpak, so nothing is stored for one and the list says so.
func TestAProgramThatThePortalDoesNotAsk(t *testing.T) {
	f, _ := made(t)
	s := keep(t, map[string]string{})
	write(t, filepath.Join(f.autostart[0], chat+".desktop"), "Chat", "X-XDP-Autostart="+chat)
	if got := portal(t, f); !slices.Equal(got, []string{""}) {
		t.Errorf("on, the list says %q", got)
	}
	if err := f.off(chat + ".desktop"); err != nil {
		t.Fatal(err)
	}
	if got := portal(t, f); s.of(chat) != "" || !slices.Equal(got, []string{"unasked"}) {
		t.Errorf("stored %q, the list says %q", s.of(chat), got)
	}
}

// On takes back a "no", but another file of the program that is off still has to hold.
func TestAllowingWithAnotherFileOff(t *testing.T) {
	f, _ := made(t)
	kept := keep(t, map[string]string{chat: "no"})
	flatpak(t, f, chat)
	write(t, filepath.Join(f.autostart[0], chat+".helper.desktop"), "Helper", "X-Flatpak="+chat)
	for _, one := range []string{chat + ".desktop", chat + ".helper.desktop"} {
		if err := f.off(one); err != nil {
			t.Fatal(err)
		}
	}
	if err := f.on(chat + ".desktop"); err != nil {
		t.Fatal(err)
	}
	if got := kept.of(chat); got != "ask" {
		t.Errorf("stored %q", got)
	}
}

// Off writes its file whatever the store does, and says what it could not do.
func TestOffWithoutTheStore(t *testing.T) {
	for name, setUp := range map[string]func(t *testing.T) *store{
		"no bus":     func(*testing.T) *store { return nil },
		"no store":   func(t *testing.T) *store { privateBus(t); return nil },
		"no reading": func(t *testing.T) *store { return keep(t, map[string]string{chat: "no"}, "GetPermission") },
		"no writing": func(t *testing.T) *store { return keep(t, map[string]string{chat: "yes"}, "SetPermission") },
	} {
		t.Run(name, func(t *testing.T) {
			f, _ := made(t)
			s := setUp(t)
			path, _ := flatpak(t, f, chat)
			err := f.off(chat + ".desktop")
			if err == nil || !strings.Contains(err.Error(), "Chat is off, but may switch itself on again") {
				t.Errorf("off says %v", err)
			}
			if !strings.Contains(text(t, path), "\nHidden=true\n") {
				t.Errorf("the file is\n%s", text(t, path))
			}
			if got := portal(t, f); !slices.Equal(got, []string{"open"}) {
				t.Errorf("the list says %q", got)
			}
			// A permission that could not be read is not written over: it might be "no".
			if name == "no reading" && s.of(chat) != "no" {
				t.Errorf("stored %q", s.of(chat))
			}
		})
	}
}

// A program that is no Flatpak is none of the store's concern.
func TestOthersNeedNoStore(t *testing.T) {
	f, _ := made(t)
	write(t, filepath.Join(f.autostart[0], "mail.desktop"), "Mail")
	for _, act := range []func(string) error{f.off, f.on} {
		if err := act("mail.desktop"); err != nil {
			t.Error(err)
		}
	}
}

// Nothing is claimed about a program that is switched on where the store says nothing.
func TestOnWithASilentStore(t *testing.T) {
	f, _ := made(t)
	flatpak(t, f, chat)
	f.off(chat + ".desktop")
	if err := f.on(chat + ".desktop"); err != nil {
		t.Errorf("on says %v", err)
	}
	if got := portal(t, f); !slices.Equal(got, []string{""}) {
		t.Errorf("the list says %q", got)
	}
}
