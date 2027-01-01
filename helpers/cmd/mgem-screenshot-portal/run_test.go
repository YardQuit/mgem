// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"context"
	"encoding/json"
	"errors"
	"net"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"syscall"
	"testing"
	"time"

	"mgem/helpers/internal/dbus"
	"mgem/helpers/internal/dbus/bustest"
	"mgem/helpers/internal/portal"
)

func number(text string) json.Number { return json.Number(text) }

// script puts a made-up mgem-screenshot before all others.
func script(t *testing.T, text string) {
	folder := t.TempDir()
	if err := os.WriteFile(filepath.Join(folder, "mgem-screenshot"), []byte("#!/bin/sh\n"+text+"\n"), 0o755); err != nil {
		t.Fatal(err)
	}
	t.Setenv("PATH", folder+":"+os.Getenv("PATH"))
}

func TestWhatMgemScreenshotSays(t *testing.T) {
	for _, one := range []struct{ script, want, problem string }{
		{`echo "$MGEM_HOLD/$1.png"; echo`, "/folder/part.png", ""},
		{`echo "$MGEM_FOR"`, "org.a.B", ""},
		{"exit 0", "", errLeft.Error()},
		{`printf '\nA password is asked for.\n'`, "", "A password is asked for."},
		{`printf '\nAnother.\n'; exit 75`, "", errTaken.Error()},
		{"echo /a.png; exit 1", "", "mgem-screenshot: exit status 1"},
		{"exit 1", "", "mgem-screenshot: exit status 1"},
		{"kill -KILL $$", "", "mgem-screenshot: signal: killed"},
	} {
		script(t, one.script)
		got, err := shoot(t.Context(), "part", app, "/folder")
		if got != one.want || (err == nil) != (one.problem == "") || err != nil && err.Error() != one.problem {
			t.Errorf("%s: %q, %v", one.script, got, err)
		}
	}
	t.Setenv("PATH", t.TempDir())
	if _, err := shoot(t.Context(), "part", app, "/folder"); err == nil || errors.Is(err, errLeft) {
		t.Errorf("without mgem-screenshot: %v", err)
	}
}

// What hangs, and does not hear that it is to end, ends with all that it has started.
func TestWhatHangs(t *testing.T) {
	patience, grace = time.Second, 300*time.Millisecond
	t.Cleanup(func() { patience, grace = 6*time.Minute, 3*time.Second })
	file := filepath.Join(t.TempDir(), "child")
	script(t, "trap '' TERM; sleep 60 & echo $! > "+file+"; wait; sleep 60")
	began := time.Now()
	_, err := shoot(t.Context(), "part", app, "/folder")
	if err == nil || err.Error() != "mgem-screenshot hangs" || time.Since(began) > 5*time.Second {
		t.Errorf("%v after %v", err, time.Since(began))
	}
	child, _ := os.ReadFile(file)
	for range 50 {
		// A process that has ended but was not waited for has no command line.
		if line, _ := os.ReadFile("/proc/" + strings.TrimSpace(string(child)) + "/cmdline"); len(line) == 0 {
			return
		}
		time.Sleep(50 * time.Millisecond)
	}
	t.Error("what it has started goes on")
}

// The kernel tells mgem-screenshot to end when this program is killed, which then can tell nobody.
func TestKilled(t *testing.T) {
	file := filepath.Join(t.TempDir(), "told")
	if os.Getenv("TEST_KILLED") != "" {
		shoot(t.Context(), "part", app, "/folder")
		return
	}
	script(t, "trap 'echo told > "+file+"; exit 1' TERM; echo > "+file+"; sleep 60 & wait")
	command := exec.Command(os.Args[0], "-test.run=^TestKilled$")
	command.Env = append(os.Environ(), "TEST_KILLED=1")
	if err := command.Start(); err != nil {
		t.Fatal(err)
	}
	said := func(want string) bool {
		for range 100 {
			if text, err := os.ReadFile(file); err == nil && string(text) == want {
				return true
			}
			time.Sleep(50 * time.Millisecond)
		}
		return false
	}
	begun := said("\n")
	command.Process.Kill()
	command.Wait()
	if !begun || !said("told\n") {
		t.Errorf("begun: %v, and it was not told", begun)
	}
}

func TestToldToEnd(t *testing.T) {
	file := filepath.Join(t.TempDir(), "told")
	script(t, "trap 'echo told > "+file+"; exit 1' TERM; sleep 60 & wait")
	ctx, cancel := context.WithCancel(t.Context())
	time.AfterFunc(300*time.Millisecond, cancel)
	if _, err := shoot(ctx, "part", app, "/folder"); !errors.Is(err, context.Canceled) {
		t.Errorf("got %v", err)
	}
	if text, _ := os.ReadFile(file); string(text) != "told\n" {
		t.Error("it was not told")
	}
}

// begun is this program as it runs on a bus of its own, with a made-up Hyprland and mgem-screenshot.
type begun struct {
	t *testing.T
	// owner is its name on the bus, and folder what it has for $XDG_RUNTIME_DIR.
	owner, folder string
	// events is its connection to Hyprland, and ended has what run returns.
	events net.Conn
	ended  chan error
}

// begin starts it. watcher is somebody on the bus.
func begin(t *testing.T, watcher *dbus.Conn) *begun {
	t.Helper()
	b := &begun{t: t, folder: t.TempDir(), ended: make(chan error, 1)}
	t.Setenv("XDG_RUNTIME_DIR", b.folder)
	t.Setenv("HYPRLAND_INSTANCE_SIGNATURE", "made-up")
	place := filepath.Join(b.folder, "hypr", "made-up")
	if err := os.MkdirAll(place, 0o700); err != nil {
		t.Fatal(err)
	}
	listener, err := net.Listen("unix", filepath.Join(place, ".socket2.sock"))
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { listener.Close() })
	script(t, `touch "$XDG_RUNTIME_DIR/asked"; case $1 in colour) echo "#ff0000" ;; *) exec sleep 60 ;; esac`)
	go func() { b.ended <- run() }()
	if b.events, err = listener.Accept(); err != nil {
		t.Fatal(err)
	}
	for range 100 {
		if b.owner, err = watcher.Owner(busName); err == nil {
			return b
		}
		time.Sleep(20 * time.Millisecond)
	}
	t.Fatal(err)
	return nil
}

// call is a call of the program.
func (b *begun) call(member string) *dbus.Message {
	return &dbus.Message{Destination: b.owner, Path: portal.Path, Interface: interfaceName, Member: member,
		Body: []any{dbus.ObjectPath("/request/1"), app, "", dbus.Dict{}}}
}

// endsWith checks that the program ends well when something has happened, and leaves no pictures.
func (b *begun) endsWith(what string) {
	b.t.Helper()
	select {
	case err := <-b.ended:
		if err != nil {
			b.t.Error(err)
		}
	case <-time.After(5 * time.Second):
		b.t.Fatalf("it goes on with %s", what)
	}
	if left, _ := filepath.Glob(filepath.Join(b.folder, folders+"*")); len(left) != 0 {
		b.t.Errorf("%v is left", left)
	}
}

// takeName has somebody call RequestName or ReleaseName for the portal's name.
func takeName(t *testing.T, from *dbus.Conn, member string, more ...any) {
	t.Helper()
	if _, err := from.Request(&dbus.Message{Destination: dbus.Bus, Path: "/org/freedesktop/DBus",
		Interface: dbus.Bus, Member: member, Body: append([]any{"org.freedesktop.portal.Desktop"}, more...)}); err != nil {
		t.Fatal(err)
	}
}

// What the bus lets through: a picture is for the portal itself to ask for, and for no one else.
func TestOnTheBus(t *testing.T) {
	stranger := bustest.Start(t)
	front, err := dbus.Session()
	if err != nil {
		t.Fatal(err)
	}
	defer front.Close()
	b := begin(t, stranger)
	refused := func(what string, from *dbus.Conn) {
		t.Helper()
		for _, member := range []string{"PickColor", "Screenshot"} {
			got, err := from.Request(b.call(member))
			if got == nil || got.ErrorName != "org.freedesktop.DBus.Error.AccessDenied" {
				t.Errorf("%s asked for %s: %+v, %v", what, member, got, err)
			}
		}
		if _, err := os.Stat(filepath.Join(b.folder, "asked")); err == nil {
			t.Errorf("%s had mgem-screenshot started", what)
		}
	}
	refused("nobody with the name", front)
	takeName(t, front, "RequestName", uint32(4))
	refused("a stranger", stranger)
	got, err := front.Request(b.call("PickColor"))
	if err != nil || got.Signature != "ua{sv}" || got.Body[0] != done {
		t.Fatalf("got %+v, %v", got, err)
	}
	values, err := got.Plain()
	if err != nil {
		t.Fatal(err)
	}
	if text, _ := json.Marshal(values); string(text) != `[0,{"color":[1,0,0]}]` {
		t.Errorf("got %s", text)
	}
	// Without the portal nobody waits for the choice.
	if _, err := front.Call(b.call("Screenshot")); err != nil {
		t.Fatal(err)
	}
	began := time.Now()
	time.Sleep(300 * time.Millisecond)
	takeName(t, front, "ReleaseName")
	if got, err := front.Read(); err != nil || got.Body[0] != failed || time.Since(began) > 4*time.Second {
		t.Errorf("got %+v, %v after %v", got, err, time.Since(began))
	}
	b.events.Close()
	b.endsWith("Hyprland gone")
}

// The portal can be there before this program, which D-Bus ends by a signal.
func TestTheSignal(t *testing.T) {
	front := bustest.Start(t)
	takeName(t, front, "RequestName", uint32(4))
	b := begin(t, front)
	if got, err := front.Request(b.call("PickColor")); err != nil || got.Body[0] != done {
		t.Fatalf("got %+v, %v", got, err)
	}
	if _, err := front.Call(b.call("Screenshot")); err != nil {
		t.Fatal(err)
	}
	for range 100 {
		if made, _ := filepath.Glob(filepath.Join(b.folder, folders+"*", "*")); len(made) == 1 {
			break
		}
		time.Sleep(20 * time.Millisecond)
	}
	syscall.Kill(os.Getpid(), syscall.SIGTERM)
	b.endsWith("the signal")
}

// The files that D-Bus and the portal find the program by have the name that it takes.
func TestTheNameInTheFiles(t *testing.T) {
	for file, line := range map[string]string{
		"mgem-screenshot.portal": "DBusName=" + busName,
		busName + ".service":     "Name=" + busName,
	} {
		if text, err := os.ReadFile(file); err != nil || !strings.Contains(string(text), "\n"+line+"\n") {
			t.Errorf("%s: %v, without %s", file, err, line)
		}
	}
}
