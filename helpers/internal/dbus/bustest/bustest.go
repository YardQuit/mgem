// SPDX-License-Identifier: GPL-3.0-or-later

// Package bustest gives a test a session bus of its own.
package bustest

import (
	"bufio"
	"os/exec"
	"path/filepath"
	"testing"

	"mgem/helpers/internal/dbus"
)

// Start makes DBUS_SESSION_BUS_ADDRESS name a new bus that ends with the test, and returns a
// connection to it. The test is skipped where there is no dbus-daemon.
func Start(t *testing.T) *dbus.Conn {
	t.Helper()
	daemon, err := exec.LookPath("dbus-daemon")
	if err != nil {
		t.Skip("there is no dbus-daemon")
	}
	address := "unix:path=" + filepath.Join(t.TempDir(), "bus")
	command := exec.Command(daemon, "--session", "--nofork", "--print-address", "--address="+address)
	said, err := command.StdoutPipe()
	if err != nil {
		t.Fatal(err)
	}
	if err := command.Start(); err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { command.Process.Kill(); command.Wait() })
	if _, err := bufio.NewReader(said).ReadString('\n'); err != nil {
		t.Fatal(err)
	}
	t.Setenv("DBUS_SESSION_BUS_ADDRESS", address)
	bus, err := dbus.Session()
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { bus.Close() })
	return bus
}
