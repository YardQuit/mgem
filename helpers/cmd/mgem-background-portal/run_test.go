// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"net"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"mgem/helpers/internal/dbus"
	"mgem/helpers/internal/dbus/bustest"
	"mgem/helpers/internal/portal"
)

// session is the whole program on a bus of its own, with a made-up hyprctl.
type session struct {
	t      *testing.T
	bus    *dbus.Conn
	heard  chan *dbus.Message
	ended  chan error
	owner  string
	folder string
}

// start runs the program. events makes the socket that Hyprland's events come from.
func start(t *testing.T, hyprctl string, events bool) (*session, net.Listener) {
	s := &session{t: t, bus: bustest.Start(t), heard: make(chan *dbus.Message, 100), ended: make(chan error, 1),
		folder: t.TempDir()}
	write(t, filepath.Join(s.folder, "hyprctl"), "#!/bin/sh\necho \"$*\" >> "+s.folder+"/asked\n"+hyprctl+"\n")
	t.Setenv("PATH", s.folder+":"+os.Getenv("PATH"))
	t.Setenv("XDG_RUNTIME_DIR", s.folder)
	t.Setenv("HYPRLAND_INSTANCE_SIGNATURE", "made-up")
	var listener net.Listener
	if events {
		folder := filepath.Join(s.folder, "hypr", "made-up")
		if err := os.MkdirAll(folder, 0o755); err != nil {
			t.Fatal(err)
		}
		var err error
		if listener, err = net.Listen("unix", filepath.Join(folder, ".socket2.sock")); err != nil {
			t.Fatal(err)
		}
		t.Cleanup(func() { listener.Close() })
	}

	if _, err := s.bus.Call(&dbus.Message{Destination: dbus.Bus, Path: "/org/freedesktop/DBus", Interface: dbus.Bus,
		Member: "AddMatch", Body: []any{"type='signal',path='" + string(portal.Path) + "'"}}); err != nil {
		t.Fatal(err)
	}
	go func() { s.ended <- run() }()
	for deadline := time.Now().Add(5 * time.Second); ; time.Sleep(10 * time.Millisecond) {
		var err error
		if s.owner, err = s.bus.Ask("GetNameOwner", busName); err == nil {
			break
		}
		if time.Now().After(deadline) {
			t.Fatal("the name was not taken")
		}
	}
	go func() {
		for {
			m, err := s.bus.Read()
			if err != nil {
				return
			}
			s.heard <- m
		}
	}()
	return s, listener
}

func (s *session) ask() { s.call("GetAppState") }

func (s *session) call(member string) {
	if _, err := s.bus.Call(&dbus.Message{Destination: s.owner, Path: portal.Path, Interface: interfaceName,
		Member: member}); err != nil {
		s.t.Fatal(err)
	}
}

// next returns the next answer to a call, or signal of the program.
func (s *session) next(within time.Duration) *dbus.Message {
	for deadline := time.After(within); ; {
		select {
		case m := <-s.heard:
			if m.Sender == s.owner {
				return m
			}
		case <-deadline:
			s.t.Fatal("nothing came")
		}
	}
}

func (s *session) ends() {
	select {
	case err := <-s.ended:
		if err != nil {
			s.t.Error(err)
		}
	case <-time.After(5 * time.Second):
		s.t.Fatal("the program goes on")
	}
}

func TestWithHyprland(t *testing.T) {
	madeUpProcesses(t)
	process(t, 10)
	s, listener := start(t, `[ "$*" = "-j clients" ] && echo '[{"class": "kitty", "pid": 10}]'`, true)
	events, err := listener.Accept()
	if err != nil {
		t.Fatal(err)
	}
	for range 2 {
		s.ask()
		got := s.next(5 * time.Second)
		if apps, ok := got.Body[0].(dbus.Dict); !ok || apps["kitty"] != uint32(1) {
			t.Fatalf("got %+v", got)
		}
	}
	// The portal writes the autostart file itself.
	s.call("EnableAutostart")
	if got := s.next(5 * time.Second); got.ErrorName != "org.freedesktop.DBus.Error.UnknownMethod" {
		t.Errorf("got %+v", got)
	}
	if _, err := events.Write([]byte("openwindow>>a,1,kitty,sh\n")); err != nil {
		t.Fatal(err)
	}
	if got := s.next(5 * time.Second); got.Type != dbus.Signal || got.Path != portal.Path ||
		got.Interface != interfaceName || got.Member != "RunningApplicationsChanged" {
		t.Errorf("got %+v", got)
	}
	events.Close()
	s.ends()
}

// It would go on asking the Hyprland of an ended session.
func TestWithoutEvents(t *testing.T) {
	s, _ := start(t, "exit 1", false)
	s.ask()
	if got := s.next(5 * time.Second); got.Type != dbus.Error || got.ErrorName != "org.freedesktop.DBus.Error.Failed" {
		t.Errorf("got %+v", got)
	}
	s.ends()
}

func TestAHyprctlThatHangs(t *testing.T) {
	portal.Patience = 500 * time.Millisecond
	t.Cleanup(func() { portal.Patience = 5 * time.Second })
	s, listener := start(t, "exec sleep 60", true)
	events, err := listener.Accept()
	if err != nil {
		t.Fatal(err)
	}
	const calls = 3 * portal.MaxWaiting
	began := time.Now()
	for range calls {
		s.ask()
	}
	refused := 0
	for range calls {
		if got := s.next(5 * time.Second); got.ErrorName == "org.freedesktop.DBus.Error.LimitsExceeded" {
			refused++
		}
	}
	// One look for the first call, one for those that waited meanwhile.
	if took := time.Since(began); took > 4*portal.Patience {
		t.Errorf("the answers took %v", took)
	}
	if asked, err := os.ReadFile(filepath.Join(s.folder, "asked")); err != nil || strings.Count(string(asked), "\n") > 2 {
		t.Errorf("hyprctl was run as %q, %v", asked, err)
	}
	if refused == 0 {
		t.Error("no call was refused, however many waited")
	}
	events.Close()
	s.ends()
}
