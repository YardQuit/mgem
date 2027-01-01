// SPDX-License-Identifier: GPL-3.0-or-later

package dbus

import (
	"bufio"
	"io"
	"net"
	"path/filepath"
	"testing"
	"time"
)

// piped returns a connection and the bus's end of it.
func piped(t *testing.T) (*Conn, net.Conn) {
	ours, bus := net.Pipe()
	t.Cleanup(func() { ours.Close(); bus.Close() })
	return newConn(ours), bus
}

func TestOnlyTheOneCalledAnswers(t *testing.T) {
	c, bus := piped(t)
	go io.Copy(io.Discard, bus)
	first, err := c.Call(&Message{Destination: ":1.2", Path: "/a", Member: "One"})
	if err != nil {
		t.Fatal(err)
	}
	second, err := c.Call(&Message{Destination: ":1.2", Path: "/a", Member: "Two"})
	if err != nil {
		t.Fatal(err)
	}
	from := func(kind Type, sender string, serial uint32, member string) *Message {
		return &Message{Type: kind, Serial: 1, Sender: sender, replySerial: serial, Member: member, ErrorName: "a.b"}
	}
	go func() {
		for _, m := range []*Message{
			from(MethodReturn, ":1.66", first, ""),   // a stranger
			from(Error, ":1.66", first, ""),          // a stranger's error
			from(MethodReturn, ":1.2", second+1, ""), // nothing that was asked
			from(Signal, ":1.2", first, "Signal"),    // a signal that claims to answer, even from the one called
			from(MethodCall, ":1.66", first, "Call"), // and a call that does
			from(MethodReturn, ":1.2", first, ""),
			from(MethodReturn, ":1.2", first, ""), // once is enough
			from(Error, Bus, second, ""),          // the bus, for one that has gone
		} {
			data, _ := m.marshal()
			bus.Write(data)
		}
	}()
	for _, want := range []struct {
		kind    Type
		sender  string
		answers uint32
	}{{Signal, ":1.2", 0}, {MethodCall, ":1.66", 0}, {MethodReturn, ":1.2", first}, {Error, Bus, second}} {
		m, err := c.Read()
		if err != nil || m.Type != want.kind || m.Sender != want.sender || m.Answers != want.answers {
			t.Fatalf("got %+v, %v, not %+v", m, err, want)
		}
	}
}

func TestOnlyOneNameIsCalled(t *testing.T) {
	c, bus := piped(t)
	go io.Copy(io.Discard, bus)
	for _, destination := range []string{"", "org.bluez"} {
		if _, err := c.Call(&Message{Destination: destination, Path: "/a", Member: "One"}); err == nil {
			t.Errorf("%q was called", destination)
		}
	}
}

func TestErrors(t *testing.T) {
	for _, m := range []*Message{{Type: Error, ErrorName: "a.b"}, {Type: Error, ErrorName: "a.b", Body: []any{uint32(1)}}, {Type: Error}} {
		if m.Err() == nil {
			t.Errorf("%+v is taken for success", m)
		}
	}
	if err := (&Message{Type: MethodReturn}).Err(); err != nil {
		t.Error(err)
	}
}

// within fails the test when f takes longer than a few seconds.
func within(t *testing.T, f func() error) {
	startTime = 100 * time.Millisecond
	t.Cleanup(func() { startTime = 5 * time.Second })
	done := make(chan error, 1)
	go func() { done <- f() }()
	select {
	case err := <-done:
		if err == nil {
			t.Error("a bus that says nothing was taken at its word")
		}
	case <-time.After(3 * time.Second):
		t.Fatal("still waiting")
	}
}

// answering starts a bus that lets a program in and answers each of its calls with a name,
// and returns a connection to it.
func answering(t *testing.T) *Conn {
	address := filepath.Join(t.TempDir(), "bus")
	listener, err := net.Listen("unix", address)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { listener.Close() })
	go func() {
		socket, err := listener.Accept()
		if err != nil {
			return
		}
		defer socket.Close()
		in := bufio.NewReader(socket)
		in.ReadString('\n') // AUTH
		io.WriteString(socket, "OK 0123\r\n")
		in.ReadString('\n') // BEGIN
		for {
			call, err := readMessage(in, maxBody, nil, nil)
			if err != nil {
				return
			}
			reply := call.Reply(":1.2")
			reply.Serial, reply.Sender = call.Serial, Bus
			data, _ := reply.marshal()
			socket.Write(data)
		}
	}()
	t.Setenv("DBUS_SYSTEM_BUS_ADDRESS", "unix:path="+address)
	c, err := System()
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { c.Close() })
	return c
}

// The time that the bus is given at the start does not run on afterwards.
func TestNoDeadlineStays(t *testing.T) {
	startTime = 100 * time.Millisecond
	t.Cleanup(func() { startTime = 5 * time.Second })
	for name, start := range map[string]func(*Conn) error{
		"after login": func(*Conn) error { return nil },
		"after Owner": func(c *Conn) error { _, err := c.Owner("org.bluez"); return err },
	} {
		t.Run(name, func(t *testing.T) {
			c := answering(t)
			if err := start(c); err != nil {
				t.Fatal(err)
			}
			time.Sleep(2 * startTime)
			call, err := c.Call(&Message{Destination: Bus, Path: "/a", Member: "One"})
			if err != nil {
				t.Fatal(err)
			}
			if m, err := c.Read(); err != nil || m.Answers != call {
				t.Fatalf("got %+v, %v", m, err)
			}
		})
	}
}

func TestBusThatSaysNothingAtLogin(t *testing.T) {
	address := filepath.Join(t.TempDir(), "bus")
	listener, err := net.Listen("unix", address)
	if err != nil {
		t.Fatal(err)
	}
	defer listener.Close()
	t.Setenv("DBUS_SYSTEM_BUS_ADDRESS", "unix:path="+address)
	within(t, func() error { _, err := System(); return err })
}

func TestBusThatDoesNotSayWhoHasAName(t *testing.T) {
	c, bus := piped(t)
	go io.Copy(io.Discard, bus)
	within(t, func() error { _, err := c.Owner("org.bluez"); return err })
}

// Patience holds for Owner too, as a service that has to be started first can take long.
func TestOwnerWaitsAsLongAsItIsTold(t *testing.T) {
	c, bus := piped(t)
	go io.Copy(io.Discard, bus)
	c.Patience = 100 * time.Millisecond
	start := time.Now()
	if _, err := c.Owner("org.bluez"); err == nil || time.Since(start) > 2*time.Second {
		t.Errorf("%v after %v", err, time.Since(start))
	}
}

// A call that is too large is answered, so that its caller does not wait for nothing.
func TestTheCallerOfALargeCallIsTold(t *testing.T) {
	c, bus := piped(t)
	c.MaxBody = 10
	go func() {
		large := &Message{Type: MethodCall, Serial: 5, Sender: ":1.7", Path: "/a", Member: "One", Body: []any{"longer than that"}}
		data, _ := large.marshal()
		bus.Write(data)
	}()
	go c.Read()
	m, err := readMessage(bus, maxBody, nil, nil)
	if err != nil || m.Type != Error || m.Destination != ":1.7" || m.replySerial != 5 {
		t.Errorf("got %+v, %v", m, err)
	}
}

func TestRequestReturnsTheErrorAndItsMessage(t *testing.T) {
	c, bus := piped(t)
	go func() {
		call, err := readMessage(bus, maxBody, nil, nil)
		if err != nil {
			return
		}
		reply := call.Refuse("org.example.No", "no such thing")
		reply.Serial, reply.Sender = call.Serial, ":1.7"
		data, _ := reply.marshal()
		bus.Write(data)
	}()
	within(t, func() error {
		reply, err := c.Request(&Message{Destination: ":1.7", Path: "/x", Member: "M", Body: []any{true}})
		if reply == nil || reply.ErrorName != "org.example.No" || err == nil {
			t.Errorf("got %v and %v", reply, err)
		}
		return err
	})
}

func TestRequestDoesNotWaitForEver(t *testing.T) {
	defer func(was time.Duration) { startTime = was }(startTime)
	startTime = 100 * time.Millisecond
	c, bus := piped(t)
	go io.Copy(io.Discard, bus)
	within(t, func() error {
		reply, err := c.Request(&Message{Destination: ":1.7", Path: "/x", Member: "M"})
		if reply != nil || err == nil {
			t.Errorf("got %v and %v", reply, err)
		}
		return err
	})
}
