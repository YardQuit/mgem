// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"bufio"
	"fmt"
	"io"
	"os/exec"
	"path/filepath"
	"slices"
	"strings"
	"testing"
	"time"

	"mgem/helpers/internal/dbus"
)

func TestOnlyWholeLines(t *testing.T) {
	for input, want := range map[string][]string{
		"1 yes\n2 no\n":                         {"1 yes", "2 no"},
		"1 yes":                                 nil,
		"1 a\n2 b":                              {"1 a"},
		strings.Repeat("x", 1000) + "\n1 yes\n": nil,
	} {
		lines := make(chan string)
		go readLines(strings.NewReader(input), lines)
		var got []string
		for line := range lines {
			got = append(got, line)
		}
		if !slices.Equal(got, want) {
			t.Errorf("%.20q: %q", input, got)
		}
	}
}

func TestArguments(t *testing.T) {
	for _, arguments := range [][]string{nil, {""}, {"dev"}, {"/a", "/b"}, {"--help"}} {
		if err := run(arguments, strings.NewReader(""), &strings.Builder{}); err == nil || !strings.HasPrefix(err.Error(), "usage") {
			t.Errorf("%q: %v", arguments, err)
		}
	}
}

// late takes nothing until it is opened, and then passes each line on.
type late struct {
	open  chan struct{}
	lines chan string
}

func (l late) Write(p []byte) (int, error) {
	<-l.open
	l.lines <- string(p)
	return len(p), nil
}

// heard writes count numbered lines to a window that reads only afterwards, and returns what
// it then gets, up to the last one.
func heard(t *testing.T, count int) []string {
	window := late{make(chan struct{}), make(chan string, count)}
	out := unblocked(window)
	for i := range count {
		fmt.Fprint(out, i)
	}
	close(window.open)
	var got []string
	for {
		select {
		case line := <-window.lines:
			got = append(got, line)
			if line == fmt.Sprint(count-1) {
				return got
			}
		case <-time.After(3 * time.Second):
			t.Fatalf("the last line never came, only %q", got)
		}
	}
}

func TestLinesWaitForASlowWindow(t *testing.T) {
	if got := heard(t, 10); len(got) != 10 {
		t.Errorf("got %q", got)
	}
}

// heard fails by itself when the newest line is not among those that are kept.
func TestTheNewestLineIsKept(t *testing.T) {
	if got := heard(t, 100); len(got) > 20 {
		t.Errorf("%d lines were kept", len(got))
	}
}

func TestAWindowThatDoesNotRead(t *testing.T) {
	_, never := io.Pipe()
	out := unblocked(never)
	done := make(chan struct{})
	go func() {
		defer close(done)
		for range 100 {
			out.Write([]byte("a line\n"))
		}
	}()
	select {
	case <-done:
	case <-time.After(3 * time.Second):
		t.Fatal("writing blocks")
	}
}

// silentBlueZ starts a bus of its own with a BlueZ that answers nothing, or only the
// registration of an agent.
func silentBlueZ(t *testing.T, takesAgent bool) {
	daemonPath, err := exec.LookPath("dbus-daemon")
	if err != nil {
		t.Skip("there is no dbus-daemon")
	}
	socket := filepath.Join(t.TempDir(), "bus")
	daemon := exec.Command(daemonPath, "--session", "--nofork", "--print-address", "--address=unix:path="+socket)
	address, err := daemon.StdoutPipe()
	if err != nil {
		t.Fatal(err)
	}
	if err := daemon.Start(); err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { daemon.Process.Kill(); daemon.Wait() })
	if _, err := bufio.NewReader(address).ReadString('\n'); err != nil {
		t.Fatal(err)
	}
	t.Setenv("DBUS_SYSTEM_BUS_ADDRESS", "unix:path="+socket)
	bus, err := dbus.System()
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { bus.Close() })
	name, err := bus.Call(&dbus.Message{
		Destination: dbus.Bus, Path: "/org/freedesktop/DBus", Interface: dbus.Bus, Member: "RequestName",
		Body: []any{bluezName, uint32(0)},
	})
	for m := (&dbus.Message{}); m.Answers != name; {
		if m, err = bus.Read(); err != nil {
			t.Fatal(err)
		}
	}
	go func() {
		for {
			m, err := bus.Read()
			if err != nil {
				return
			}
			if takesAgent && m.Member == "RegisterAgent" {
				bus.Send(m.Reply())
			}
		}
	}()
}

func TestBlueZThatDoesNotAnswer(t *testing.T) {
	for name, takesAgent := range map[string]bool{"to the agent": false, "to the pairing": true} {
		t.Run(name, func(t *testing.T) {
			silentBlueZ(t, takesAgent)
			oldRegister, oldPair := registerTime, pairTime
			registerTime, pairTime = 200*time.Millisecond, 200*time.Millisecond
			defer func() { registerTime, pairTime = oldRegister, oldPair }()
			if takesAgent {
				registerTime = time.Minute
			} else {
				pairTime = time.Minute
			}
			input, window := io.Pipe()
			defer window.Close()
			done := make(chan error, 1)
			go func() { done <- run([]string{"/org/bluez/hci0/dev_AA"}, input, io.Discard) }()
			select {
			case err := <-done:
				if err == nil || !strings.Contains(err.Error(), "in time") {
					t.Error(err)
				}
			case <-time.After(3 * time.Second):
				t.Fatal("still waiting")
			}
		})
	}
}
