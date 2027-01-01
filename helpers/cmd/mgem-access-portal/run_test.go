// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"context"
	"net"
	"os"
	"os/exec"
	"path/filepath"
	"reflect"
	"strings"
	"testing"
	"time"

	"mgem/helpers/internal/dbus"
	"mgem/helpers/internal/dbus/bustest"
	"mgem/helpers/internal/portal"
)

// script has the window be a script.
func script(t *testing.T, text string) {
	t.Helper()
	file := filepath.Join(t.TempDir(), "window")
	if err := os.WriteFile(file, []byte("#!/bin/sh\n"+text+"\n"), 0o755); err != nil {
		t.Fatal(err)
	}
	usual := window
	window = []string{file}
	t.Cleanup(func() { window = usual })
}

// shorten has the times of a window be these.
func shorten(t *testing.T, whole, start, still time.Duration) {
	before := []time.Duration{patience, starting, silence, grace}
	patience, starting, silence, grace = whole, start, still, 300*time.Millisecond
	t.Cleanup(func() { patience, starting, silence, grace = before[0], before[1], before[2], before[3] })
}

func TestWhatTheWindowSays(t *testing.T) {
	for _, one := range []struct {
		script  string
		want    answer
		problem string
	}{
		{`printf '1\n2\n{"answer":"allow","chosen":[1,0]}\n' >&3`, answer{"allow", []int{1, 0}}, ""},
		{`printf '{"answer":"deny"}\n3\n' >&3`, answer{Answer: "deny"}, ""},
		{`printf '{"answer":"%s"}\n' "$(printf %s "$MGEM_QUESTION" | tr -dc a-z | cut -c1-20)" >&3`, answer{Answer: "askerorgatitleayitsu"}, ""},
		{`printf '{"answer":"allow"}' >&3`, answer{}, "the window has ended without an answer"},
		{`printf '{"answer":"allow"}\n' >&3; exit 1`, answer{}, "the window: exit status 1"},
		{"exit 0", answer{}, "the window has ended without an answer"},
		{"kill -KILL $$", answer{}, "the window: signal: killed"},
		{`printf '1\n{"answer":"allow"}\n'`, answer{}, "the window has ended without an answer"},
	} {
		script(t, one.script)
		got, err := show(t.Context(), question{Asker: app, Title: "May it?", Choices: []choice{}})
		if !reflect.DeepEqual(got, one.want) || (err == nil) != (one.problem == "") || err != nil && err.Error() != one.problem {
			t.Errorf("%s: %+v, %v", one.script, got, err)
		}
	}
	window = []string{"/nowhere"}
	if _, err := show(t.Context(), question{}); err == nil {
		t.Error("an answer without a window")
	}
}

// A window that does not start, falls silent or is never answered is ended, with all that it started.
func TestAWindowThatStays(t *testing.T) {
	file := filepath.Join(t.TempDir(), "child")
	hangs := "trap '' TERM; sleep 60 & echo $! > " + file + "; wait; sleep 60"
	for name, one := range map[string]struct {
		script              string
		whole, start, still time.Duration
		problem             string
	}{
		"never begins": {hangs, time.Minute, 500 * time.Millisecond, time.Minute, "the window: the window hangs"},
		"falls silent": {"echo 1 >&3; " + hangs, time.Minute, time.Minute, 500 * time.Millisecond, "the window: the window hangs"},
		"no answer": {"while echo 1 >&3; do sleep 0.1; done & " + hangs, time.Second, time.Minute, 500 * time.Millisecond,
			"the window: nobody has answered"},
	} {
		shorten(t, one.whole, one.start, one.still)
		script(t, one.script)
		began := time.Now()
		if _, err := show(t.Context(), question{}); err == nil || err.Error() != one.problem || time.Since(began) > 5*time.Second {
			t.Errorf("%s: %v after %v", name, err, time.Since(began))
		}
		child, _ := os.ReadFile(file)
		if !gone(strings.TrimSpace(string(child))) {
			t.Errorf("%s: what it has started goes on", name)
		}
	}
}

// gone waits for a process to end. One that was not waited for yet has no command line.
func gone(process string) bool {
	for range 50 {
		if line, _ := os.ReadFile("/proc/" + process + "/cmdline"); len(line) == 0 {
			return true
		}
		time.Sleep(50 * time.Millisecond)
	}
	return false
}

// The window ends with this program, also when that is killed.
func TestKilled(t *testing.T) {
	file := filepath.Join(t.TempDir(), "window")
	if os.Getenv("TEST_KILLED") != "" {
		window = []string{os.Getenv("TEST_KILLED")}
		show(t.Context(), question{})
		return
	}
	script(t, "echo $$ > "+file+"; exec sleep 60")
	command := exec.Command(os.Args[0], "-test.run=^TestKilled$")
	command.Env = append(os.Environ(), "TEST_KILLED="+window[0])
	if err := command.Start(); err != nil {
		t.Fatal(err)
	}
	var process []byte
	for range 100 {
		if process, _ = os.ReadFile(file); len(process) > 1 {
			break
		}
		time.Sleep(50 * time.Millisecond)
	}
	command.Process.Kill()
	command.Wait()
	if len(process) < 2 || !gone(strings.TrimSpace(string(process))) {
		t.Errorf("the window %q goes on", process)
	}
}

// The whole program on a bus: who may ask, and that it ends its window with Hyprland.
func TestRun(t *testing.T) {
	watcher := bustest.Start(t)
	folder := t.TempDir()
	t.Setenv("XDG_RUNTIME_DIR", folder)
	t.Setenv("HYPRLAND_INSTANCE_SIGNATURE", "made-up")
	place := filepath.Join(folder, "hypr", "made-up")
	if err := os.MkdirAll(place, 0o700); err != nil {
		t.Fatal(err)
	}
	listener, err := net.Listen("unix", filepath.Join(place, ".socket2.sock"))
	if err != nil {
		t.Fatal(err)
	}
	defer listener.Close()
	script(t, "echo $$ > "+folder+"/window; exec sleep 60")
	ended := make(chan error, 1)
	go func() { ended <- run() }()
	events, err := listener.Accept()
	if err != nil {
		t.Fatal(err)
	}
	var owner string
	for range 100 {
		if owner, err = watcher.Owner(busName); err == nil {
			break
		}
		time.Sleep(20 * time.Millisecond)
	}
	if err != nil {
		t.Fatal(err)
	}
	call := &dbus.Message{Destination: owner, Path: portal.Path, Interface: interfaceName, Member: "AccessDialog",
		Body: []any{dbus.ObjectPath("/request/1"), app, "", "May it?", "", "", dbus.Dict{}}}
	if reply, err := watcher.Request(call); err == nil || reply == nil {
		t.Fatalf("one that is not the portal was answered with %+v, %v", reply, err)
	}
	if _, err := os.Stat(folder + "/window"); err == nil {
		t.Fatal("one that is not the portal has shown a question")
	}
	if _, err := watcher.Request(&dbus.Message{Destination: dbus.Bus, Path: "/org/freedesktop/DBus", Interface: dbus.Bus,
		Member: "RequestName", Body: []any{"org.freedesktop.portal.Desktop", uint32(0)}}); err != nil {
		t.Fatal(err)
	}
	// That the name has an owner now comes to the program over the bus, too.
	var process []byte
	for range 20 {
		if _, err := watcher.Call(call); err != nil {
			t.Fatal(err)
		}
		time.Sleep(100 * time.Millisecond)
		if process, _ = os.ReadFile(folder + "/window"); len(process) > 1 {
			break
		}
	}
	if len(process) < 2 {
		t.Fatal("no question")
	}
	events.Close()
	select {
	case <-ended:
	case <-time.After(5 * time.Second):
		t.Fatal("it goes on without Hyprland")
	}
	if !gone(strings.TrimSpace(string(process))) {
		t.Error("the window goes on")
	}
}

func TestToldToEnd(t *testing.T) {
	script(t, "sleep 60")
	ctx, cancel := context.WithCancel(t.Context())
	time.AfterFunc(200*time.Millisecond, cancel)
	began := time.Now()
	if _, err := show(ctx, question{}); err == nil || time.Since(began) > 5*time.Second {
		t.Errorf("%v after %v", err, time.Since(began))
	}
}

// The name is written in three places, which have to agree.
func TestTheNameInTheFiles(t *testing.T) {
	for file, want := range map[string]string{
		"mgem-access.portal": "DBusName=" + busName + "\n",
		busName + ".service": "Name=" + busName + "\n",
	} {
		if text, err := os.ReadFile(file); err != nil || !strings.Contains(string(text), want) {
			t.Errorf("%s: %v, without %q", file, err, want)
		}
	}
}
