// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"bufio"
	"io"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"mgem/helpers/internal/dbus"
)

func TestArguments(t *testing.T) {
	for _, arguments := range [][]string{nil, {""}, {"dev"}, {"/a", "/b"}, {"--help"}} {
		if err := run(arguments, strings.NewReader(""), &strings.Builder{}); err == nil || !strings.HasPrefix(err.Error(), "usage") {
			t.Errorf("%q: %v", arguments, err)
		}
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
