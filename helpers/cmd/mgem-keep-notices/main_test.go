// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"bufio"
	"encoding/json"
	"fmt"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"mgem/helpers/internal/dbus"
)

func TestArguments(t *testing.T) {
	for _, arguments := range [][]string{nil, {"/a", "/b"}, {"a", "/b", "/c"}, {"/a", "/b", "/c", "/d"}} {
		if err := run(arguments, strings.NewReader(""), io.Discard); err == nil || !strings.HasPrefix(err.Error(), "usage") {
			t.Errorf("%q: %v", arguments, err)
		}
	}
}

// realBus starts a bus of its own.
func realBus(t *testing.T) {
	path, err := exec.LookPath("dbus-daemon")
	if err != nil {
		t.Skip("there is no dbus-daemon")
	}
	socket := filepath.Join(t.TempDir(), "bus")
	daemon := exec.Command(path, "--session", "--nofork", "--print-address", "--address=unix:path="+socket)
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
	t.Setenv("DBUS_SESSION_BUS_ADDRESS", "unix:path="+socket)
}

// client is a program that sends notices, on a connection of its own.
type client struct {
	t   *testing.T
	bus *dbus.Conn
	to  string
}

func newClient(t *testing.T) *client {
	bus, err := dbus.Session()
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { bus.Close() })
	c := &client{t: t, bus: bus}
	for end := time.Now().Add(5 * time.Second); c.to == ""; time.Sleep(10 * time.Millisecond) {
		if c.to, err = bus.Ask("GetNameOwner", serviceName); err != nil && time.Now().After(end) {
			t.Fatal(err)
		}
	}
	return c
}

// call returns the answer to a call. A whole Notify cannot be sent, as Conn writes no dictionaries;
// tests/notices.sh has programs that do.
func (c *client) call(member string, arguments ...any) *dbus.Message {
	id, err := c.bus.Call(&dbus.Message{Destination: c.to, Path: servicePath, Interface: serviceName, Member: member, Body: arguments})
	for {
		if err != nil {
			c.t.Fatal(err)
		}
		var m *dbus.Message
		if m, err = c.bus.Read(); err == nil && m.Answers == id {
			return m
		}
	}
}

// All of it together, on a real bus: it serves after the rules, keeps what is there, and writes
// it down at the end.
func TestOnABus(t *testing.T) {
	realBus(t)
	folder := t.TempDir()
	file := filepath.Join(folder, "state/notices.json")
	os.MkdirAll(filepath.Dir(file), 0o700)
	os.WriteFile(file, []byte(fmt.Sprintf(`{"bus": "x", "last": 4, "notices": [{"id": 4, "title": "a letter", "unread": true, "time": %d}]}`,
		time.Now().UnixMilli())), 0o600)
	in, wishes := io.Pipe()
	told, out := io.Pipe()
	ended := make(chan error, 1)
	go func() { ended <- run([]string{file, filepath.Join(folder, "pictures"), "/none"}, in, out) }()
	lines := bufio.NewScanner(told)
	hear := func(what string) any {
		for lines.Scan() {
			var one map[string]any
			json.Unmarshal(lines.Bytes(), &one)
			if found, is := one[what]; is {
				return found
			}
		}
		t.Fatal("it says nothing of " + what)
		return nil
	}
	asking, err := dbus.Session()
	if err != nil {
		t.Fatal(err)
	}
	defer asking.Close()
	if _, err := asking.Ask("GetNameOwner", serviceName); err == nil {
		t.Error("it serves before it knows the rules")
	}
	io.WriteString(wishes, `{"do": "rules"}`+"\n")
	if hear("serving") != true || hear("unread") != 1.0 {
		t.Error("what it says at the start")
	}
	c := newClient(t)
	if m := c.call("GetServerInformation"); m.Err() != nil || m.Signature != "ssss" {
		t.Errorf("%+v", m)
	}
	if m := c.call("CloseNotification", uint32(4)); m.Err() != nil {
		t.Errorf("%+v", m)
	}
	if m := c.call("Notify", "x"); m.Err() == nil {
		t.Error("wrong arguments were taken")
	}
	io.WriteString(wishes, `{"do": "read", "id": 4}`+"\n")
	if hear("gone") != 4.0 || hear("unread") != 0.0 {
		t.Error("what it says of one that was read")
	}
	wishes.Close()
	select {
	case err := <-ended:
		if err != nil {
			t.Error(err)
		}
	case <-time.After(5 * time.Second):
		t.Fatal("it goes on without the shell")
	}
	data, _ := os.ReadFile(file)
	if !strings.Contains(string(data), `"unread":false`) {
		t.Errorf("the file has %s", data)
	}
}
