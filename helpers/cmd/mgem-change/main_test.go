// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"bufio"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"strconv"
	"strings"
	"sync"
	"syscall"
	"testing"

	"mgem/helpers/internal/dbus"
)

// window is the number of the process that started the tests.
var window = strconv.Itoa(os.Getppid())

// service starts a bus of its own with a service org.example.Service, and returns what it was asked for, each as the
// path, the method and the arguments. Where answers that, and Hang gets no answer.
func service(t *testing.T) func() string {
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
	if _, err := bus.Request(&dbus.Message{
		Destination: dbus.Bus, Path: "/org/freedesktop/DBus", Interface: dbus.Bus, Member: "RequestName",
		Body: []any{"org.example.Service", uint32(0)},
	}); err != nil {
		t.Fatal(err)
	}
	var turn sync.Mutex
	var asked []string
	go func() {
		for {
			m, err := bus.Read()
			if err != nil {
				return
			}
			if m.Type != dbus.MethodCall {
				continue
			}
			given, _ := m.Plain()
			turn.Lock()
			asked = append(asked, fmt.Sprint(m.Path, " ", m.Member, " ", given, " ", m.Flags&dbus.MayAsk != 0))
			turn.Unlock()
			switch m.Member {
			case "Where":
				bus.Send(m.Reply(dbus.ObjectPath("/found")))
			case "Refuse":
				bus.Send(m.Refuse("org.example.NotAuthorized", "no"))
			case "Again":
				bus.Send(m.Refuse("org.example.Error", "ALREADY_ENABLED: ssh"))
			case "Hang":
			default:
				bus.Send(m.Reply("done"))
			}
		}
	}()
	return func() string {
		turn.Lock()
		defer turn.Unlock()
		return strings.Join(asked, "; ")
	}
}

// calls returns the text of a list of calls, each its method and what more there is to say of it.
func calls(each ...string) string {
	var all []string
	for _, one := range each {
		method, more, _ := strings.Cut(one, " ")
		if !strings.Contains(more, `"from"`) {
			more += `, "path": "/it"`
		}
		if !strings.Contains(more, `"signature"`) {
			more += `, "signature": "", "arguments": []`
		}
		if !strings.Contains(more, `"limit"`) {
			more += `, "limit": 20`
		}
		all = append(all, fmt.Sprintf(`{"service": "org.example.Service", "interface": "org.example", "method": %q%s}`,
			method, more))
	}
	return "[" + strings.Join(all, ",") + "]"
}

func TestCalls(t *testing.T) {
	for name, one := range map[string]struct {
		calls       []string
		asked, said string
	}{
		"one after the other": {
			[]string{`One , "signature": "sb", "arguments": ["a", true]`, "Two "},
			"/it One [a true] true; /it Two [] true", `{"result":["done"]}|{"result":["done"]}|`,
		},
		"an object that another call finds": {
			[]string{"Where ", `One , "from": 0`}, "/it Where [] true; /found One [] true",
			`{"result":["/found"]}|{"result":["done"]}|`,
		},
		"an object that was not found": {
			[]string{"One ", `Two , "from": 0`, "Three "}, "/it One [] true",
			`{"result":["done"]}|{"error":{"name":"","message":"The service did not say where that is"}}|`,
		},
		"none after a refusal": {
			[]string{"One ", "Refuse ", "Two "}, "/it One [] true; /it Refuse [] true",
			`{"result":["done"]}|{"error":{"name":"org.example.NotAuthorized","message":"no"}}|`,
		},
		"what is so already is no failure": {
			[]string{`Again , "fine": ["ALREADY_ENABLED"]`, "Two "}, "/it Again [] true; /it Two [] true",
			`{"result":[]}|{"result":["done"]}|`,
		},
		"but only where that is said": {
			[]string{`Again , "fine": ["NOT_ENABLED"]`, "Two "}, "/it Again [] true",
			`{"error":{"name":"org.example.Error","message":"ALREADY_ENABLED: ssh"}}|`,
		},
		"nor where the error says it further on": {
			[]string{`Again , "fine": ["ssh", "ENABLED"]`, "Two "}, "/it Again [] true",
			`{"error":{"name":"org.example.Error","message":"ALREADY_ENABLED: ssh"}}|`,
		},
		"none after one that hangs": {
			[]string{`Hang , "limit": 1`, "Two "}, "/it Hang [] true",
			`{"error":{"name":"org.freedesktop.DBus.Error.NoReply","message":"The service did not answer in time"}}|`,
		},
	} {
		t.Run(name, func(t *testing.T) {
			asked := service(t)
			var said strings.Builder
			if err := run(calls(one.calls...), window, &said); err != nil {
				t.Fatal(err)
			}
			if got := asked(); got != one.asked {
				t.Errorf("asked for %s, not %s", got, one.asked)
			}
			if got := strings.ReplaceAll(said.String(), "\n", "|"); got != one.said {
				t.Errorf("said %s, not %s", got, one.said)
			}
		})
	}
}

// Nothing is done of a list that is wrong further on.
func TestListsThatAreNotUnderstood(t *testing.T) {
	asked := service(t)
	good := calls("One ")
	for _, text := range []string{
		"", "[]", "{}", "null", good + good, good + "x", calls("One ", `Two , "signature": "s", "arguments": [1]`),
		calls("One ", `Two , "from": 1`), calls("One ", `Two , "from": -1`), calls("One ", `Two , "limit": 0`),
		calls("One ", `Two , "more": 1`),
		strings.Replace(calls("One ", "Two "), `"/it"`, `"it"`, 1),
	} {
		var said strings.Builder
		if err := run(text, window, &said); err == nil || !strings.Contains(said.String(), "not understood") {
			t.Errorf("%s: %v, %s", text, err, said.String())
		}
	}
	if got := asked(); got != "" {
		t.Errorf("asked for %s", got)
	}
}

func TestAServiceThatIsNotThere(t *testing.T) {
	service(t)
	var said strings.Builder
	err := run(strings.ReplaceAll(calls("One "), "org.example.Service", "org.example.None"), window, &said)
	if err != nil || !strings.Contains(said.String(), "NameHasNoOwner") {
		t.Errorf("%v, %s", err, said.String())
	}
}

func TestNothingIsDoneWithoutItsWindow(t *testing.T) {
	asked := service(t)
	for _, other := range []string{"", "1x", strconv.Itoa(os.Getpid())} {
		var said strings.Builder
		if err := run(calls("One "), other, &said); err == nil || !strings.Contains(said.String(), "is gone") {
			t.Errorf("%q: %v, %s", other, err, said.String())
		}
	}
	if got := asked(); got != "" {
		t.Errorf("asked for %s", got)
	}
}

// The file's mode closes the process as well, but only where the package has installed it.
func TestTheProcessClosesItself(t *testing.T) {
	const getDumpable, setDumpable = syscall.PR_GET_DUMPABLE, syscall.PR_SET_DUMPABLE
	if _, _, err := syscall.RawSyscall(syscall.SYS_PRCTL, setDumpable, 1, 0); err != 0 {
		t.Fatal(err)
	}
	if err := alone(window); err != nil {
		t.Fatal(err)
	}
	if open, _, err := syscall.RawSyscall(syscall.SYS_PRCTL, getDumpable, 0, 0); open != 0 || err != 0 {
		t.Errorf("others can read its memory: %d, %v", open, err)
	}
}

func TestUntraced(t *testing.T) {
	for status, good := range map[string]bool{
		"Name:\tmgem-change\nPPid:\t7\nTracerPid:\t0\nUid:\t1000\n": true,
		"Name:\tmgem-change\nPPid:\t0\nTracerPid:\t812\nUid:\t0\n":  false,
		"TracerPid:\t10\n":               false,
		"TracerPid:\t\n":                 false,
		"Name:\tTracerPid:\t0\n":         false,
		"Name:\tmgem-change\nPPid:\t0\n": false,
		"":                               false,
	} {
		if err := untraced(status); (err == nil) != good {
			t.Errorf("%q: %v", status, err)
		}
	}
}

// Nobody else may read the file, or the kernel leaves the process open until it closes itself.
func TestThePackageKeepsTheFileFromBeingRead(t *testing.T) {
	spec, err := os.ReadFile("../../../packaging/mgem-helpers.spec")
	if err != nil {
		t.Fatal(err)
	}
	if !strings.Contains(string(spec), "\n%attr(0711, root, root) %{_libexecdir}/mgem-change\n") {
		t.Error("mgem-change is not installed with the mode 0711")
	}
}
