// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"errors"
	"os"
	"path/filepath"
	"reflect"
	"strconv"
	"strings"
	"syscall"
	"testing"

	"mgem/helpers/internal/dbus"
)

func call(member, signature string, body ...any) *dbus.Message {
	return &dbus.Message{Type: dbus.MethodCall, Serial: 1, Path: portalPath, Interface: interfaceName,
		Member: member, Signature: signature, Body: body, Sender: ":1.2"}
}

// process makes up a process, with a root that may have a .flatpak-info.
func process(t *testing.T, pid int) (info string) {
	root := filepath.Join(processes, strconv.Itoa(pid), "root")
	if err := os.MkdirAll(root, 0o755); err != nil {
		t.Fatal(err)
	}
	return filepath.Join(root, ".flatpak-info")
}

func madeUpProcesses(t *testing.T) {
	processes = t.TempDir()
	t.Cleanup(func() { processes = "/proc" })
}

func write(t *testing.T, path, text string) {
	if err := os.WriteFile(path, []byte(text), 0o755); err != nil {
		t.Fatal(err)
	}
}

// A window's class need not be the ID of its Flatpak, and the portal ends a refused program
// that it takes to have no window.
func TestAFlatpakByItsSandbox(t *testing.T) {
	madeUpProcesses(t)
	write(t, process(t, 10), "[Instance]\nname=no\n[Application]\nruntime=x\nname=com.discordapp.Discord\n[Context]\nname=no\n")
	process(t, 11)
	write(t, process(t, 12), "[Runtime]\nruntime=org.gnome.Sdk\nname=org.gnome.Sdk\n")
	p := &portal{windows: func() ([]window, error) {
		return []window{{"discord", 10}, {"kitty", 11}, {"", 11}, {"sh", 12}}, nil
	}}
	got := p.answer(call("GetAppState", ""))[0]
	want := []any{dbus.Dict{"com.discordapp.Discord": uint32(1), "kitty": uint32(1)}}
	if got.Type != dbus.MethodReturn || !reflect.DeepEqual(got.Body, want) {
		t.Errorf("got %+v", got)
	}
}

// mgem-terminal keeps its memory to itself. Its window must not leave the portal without an
// answer for as long as it is open.
func TestAProcessThatCannotBeLookedInto(t *testing.T) {
	if os.Getuid() == 0 {
		t.Skip("root may look into everything")
	}
	madeUpProcesses(t)
	for pid, numbers := range map[int]string{20: "20", 21: "21\t2"} {
		if err := os.WriteFile(process(t, pid), nil, 0); err != nil {
			t.Fatal(err)
		}
		write(t, filepath.Join(processes, strconv.Itoa(pid), "status"), "Name:\tx\nNSpid:\t"+numbers+"\n")
	}
	if id, err := program(window{"mgem-terminal", 20}); err != nil || id != "mgem-terminal" {
		t.Errorf("a program of the computer: %q, %v", id, err)
	}
	// One in a sandbox of some kind, and one of which nothing is said.
	process(t, 22)
	if err := os.WriteFile(process(t, 22), nil, 0); err != nil {
		t.Fatal(err)
	}
	for _, pid := range []int{21, 22} {
		if id, err := program(window{"a", pid}); err == nil {
			t.Errorf("process %d was told to be %q", pid, id)
		}
	}
}

func TestAWindowThatCannotBeTold(t *testing.T) {
	madeUpProcesses(t)
	process(t, 1)
	other := filepath.Join(t.TempDir(), "info")
	write(t, other, "[Application]\nname=org.a.B\n")
	if err := os.Symlink(other, process(t, 2)); err != nil {
		t.Fatal(err)
	}
	if err := syscall.Mkfifo(process(t, 3), 0o600); err != nil {
		t.Fatal(err)
	}
	write(t, process(t, 4), "[Application]\nname=org.a.B\n"+strings.Repeat("#", maxInfo))
	write(t, process(t, 5), "[Instance]\nname=org.a.B\n")
	write(t, process(t, 6), "[Application]\nname=a\x00b\n")
	if err := os.Mkdir(process(t, 7), 0o755); err != nil {
		t.Fatal(err)
	}
	// 8 is gone, and 0 and -1 are what Hyprland says of a window whose process it does not know.
	for _, pid := range []int{2, 3, 4, 5, 6, 7, 8, 0, -1} {
		p := &portal{windows: func() ([]window, error) { return []window{{"a", 1}, {"b", pid}}, nil }}
		if got := p.answer(call("GetAppState", ""))[0]; got.Type != dbus.Error {
			t.Errorf("with process %d: %+v", pid, got.Body)
		}
	}
}

// An empty list would have the portal take every program to be without a window.
func TestNoAnswerWithoutHyprland(t *testing.T) {
	looks := 0
	p := &portal{windows: func() ([]window, error) { looks++; return nil, errors.New("no Hyprland") }}
	for _, got := range p.answer(call("GetAppState", ""), call("GetAppState", "")) {
		if got.Type != dbus.Error {
			t.Errorf("got %+v", got)
		}
	}
	if looks != 1 {
		t.Errorf("looked %d times for two calls that waited", looks)
	}
}

func TestEveryProgramMayRun(t *testing.T) {
	got := (&portal{}).answer(call("NotifyBackground", "oss", dbus.ObjectPath("/a"), "org.a.B", "B"))[0]
	if want := []any{uint32(0), dbus.Dict{"result": uint32(2)}}; !reflect.DeepEqual(got.Body, want) {
		t.Errorf("got %+v", got)
	}
}

func TestCallsThatAreNone(t *testing.T) {
	elsewhere, other := call("GetAppState", ""), call("GetAppState", "")
	elsewhere.Path, other.Interface = "/a", "org.a.B"
	for _, m := range []*dbus.Message{elsewhere, other, call("Quit", ""), call("GetAppState", "s", "a"),
		// The portal writes the autostart file itself.
		call("EnableAutostart", "sbasu", "org.a.B", true, []string{"b"}, uint32(0))} {
		if got := (&portal{}).answer(m)[0]; got.Type != dbus.Error {
			t.Errorf("%+v was answered with %+v", m, got)
		}
	}
}

func TestEventsOfWindows(t *testing.T) {
	changes := 0
	follow(strings.NewReader("workspace>>2\nopenwindow>>a,1,kitty,sh\nwindowtitle>>a\nclosewindow>>a\n"),
		func() { changes++ })
	if changes != 2 {
		t.Errorf("%d changes", changes)
	}
}

func TestWhatHyprlandPrints(t *testing.T) {
	got, err := listed([]byte(`[{"class": "org.a.B", "title": "x", "pid": 7}, {"class": "", "pid": -1}]`))
	if err != nil || !reflect.DeepEqual(got, []window{{"org.a.B", 7}, {"", -1}}) {
		t.Errorf("got %+v, %v", got, err)
	}
	if _, err := listed([]byte("unknown request")); err == nil {
		t.Error("what is no list was taken")
	}
}

// The files that D-Bus and the portal find the program by have the name that it takes.
func TestTheNameInTheFiles(t *testing.T) {
	for file, line := range map[string]string{
		"mgem-background.portal": "DBusName=" + busName,
		busName + ".service":     "Name=" + busName,
	} {
		if text, err := os.ReadFile(file); err != nil || !strings.Contains(string(text), "\n"+line+"\n") {
			t.Errorf("%s: %v, without %s", file, err, line)
		}
	}
}
