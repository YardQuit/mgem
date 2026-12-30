// SPDX-License-Identifier: GPL-3.0-or-later

// Package dbus is as much of D-Bus as MGEM's helpers need: a connection to the system bus,
// and messages whose arguments are strings, object paths and unsigned numbers. It reads
// strictly and starts no goroutines.
//
// A program calls with Conn.Call and reads with Conn.Read in one loop, which gives it both
// the calls made to it and the answers to its own. Conn.Owner reads for itself and drops
// what else arrives, so it cannot be used once a goroutine reads: ask for the names that are
// needed first. Read has taken the arguments of a call apart before the program sees it, so
// look at its Sender, Path, Interface and Member, and then at its Signature, before its Body.
package dbus

import (
	"bufio"
	"encoding/hex"
	"errors"
	"fmt"
	"io"
	"net"
	"os"
	"strconv"
	"strings"
	"sync"
	"time"
)

// Bus is the name that the bus itself answers to and sends from.
const Bus = "org.freedesktop.DBus"

// How long the bus may take to let a program in, and to say who has a name. A test
// shortens it.
var startTime = 5 * time.Second

// Conn is a connection to a bus. One goroutine may read while another one calls and sends.
type Conn struct {
	socket net.Conn
	in     *bufio.Reader
	serial uint32

	mutex sync.Mutex
	// pending has, for each call that waits for its answer, who was called.
	pending map[uint32]string
}

// System connects to the system bus, or to the one that DBUS_SYSTEM_BUS_ADDRESS names. A
// program that runs as root, or with more rights than who started it, must not use it as it
// is: whoever set the variable would choose what the program takes for the system.
func System() (*Conn, error) {
	address := os.Getenv("DBUS_SYSTEM_BUS_ADDRESS")
	if address == "" {
		address = "unix:path=/run/dbus/system_bus_socket"
	}
	path, err := socketPath(address)
	if err != nil {
		return nil, err
	}
	socket, err := net.Dial("unix", path)
	if err != nil {
		return nil, err
	}
	c, err := open(socket)
	if err != nil {
		socket.Close()
		return nil, fmt.Errorf("the system bus: %w", err)
	}
	return c, nil
}

// socketPath returns where the socket of an address is, as net.Dial takes it.
func socketPath(address string) (string, error) {
	for one := range strings.SplitSeq(address, ";") {
		keys, found := strings.CutPrefix(one, "unix:")
		if !found {
			continue
		}
		for pair := range strings.SplitSeq(keys, ",") {
			if path, found := strings.CutPrefix(pair, "path="); found {
				return path, nil
			}
			if name, found := strings.CutPrefix(pair, "abstract="); found {
				return "@" + name, nil
			}
		}
	}
	return "", fmt.Errorf("no Unix socket in the bus address %q", address)
}

func newConn(socket net.Conn) *Conn {
	return &Conn{socket: socket, in: bufio.NewReader(socket), pending: map[uint32]string{}}
}

// open logs in on a new connection and takes a name on the bus.
func open(socket net.Conn) (*Conn, error) {
	c := newConn(socket)
	// A bus that says nothing must not keep the program for ever.
	if err := socket.SetDeadline(time.Now().Add(startTime)); err != nil {
		return nil, err
	}
	// The bus sees for itself which user is at the other end of a Unix socket.
	user := hex.EncodeToString([]byte(strconv.Itoa(os.Getuid())))
	if _, err := fmt.Fprintf(socket, "\x00AUTH EXTERNAL %s\r\n", user); err != nil {
		return nil, err
	}
	answer, err := c.in.ReadSlice('\n')
	if err != nil {
		return nil, err
	}
	if !strings.HasPrefix(string(answer), "OK ") {
		return nil, errors.New("the bus did not let us in")
	}
	if _, err := io.WriteString(socket, "BEGIN\r\n"); err != nil {
		return nil, err
	}
	reply, err := c.ask("Hello")
	if err != nil {
		return nil, err
	}
	if err := reply.Err(); err != nil {
		return nil, err
	}
	return c, socket.SetDeadline(time.Time{})
}

// ask calls the bus itself and waits for the answer. Whatever else arrives meanwhile is
// dropped, so it is for a program that has not yet offered anything to be called.
func (c *Conn) ask(member string, arguments ...any) (*Message, error) {
	call, err := c.Call(&Message{Destination: Bus, Path: "/org/freedesktop/DBus", Interface: Bus, Member: member, Body: arguments})
	if err != nil {
		return nil, err
	}
	for {
		m, err := c.Read()
		if err != nil || m.Answers == call {
			return m, err
		}
	}
}

// Owner returns the unique name of the program that has a name, after starting it where the
// bus knows how. Calls go to that name, so that only that program can answer them. It is for
// the start of a program, before any goroutine calls Read: whatever else arrives meanwhile is
// dropped.
func (c *Conn) Owner(name string) (string, error) {
	if err := c.socket.SetReadDeadline(time.Now().Add(startTime)); err != nil {
		return "", err
	}
	// Where the bus cannot start it, it may be running all the same, so the answer is not looked at.
	if _, err := c.ask("StartServiceByName", name, uint32(0)); err != nil {
		return "", err
	}
	reply, err := c.ask("GetNameOwner", name)
	if err != nil {
		return "", err
	}
	if err := reply.Err(); err != nil {
		return "", err
	}
	if reply.Signature != "s" {
		return "", errors.New("the bus did not say who has " + name)
	}
	return reply.Body[0].(string), c.socket.SetReadDeadline(time.Time{})
}

// Call sends a method call to m.Destination, which is the Bus or a unique name as Owner
// returns it. It does not wait: Read returns the answer, with the number that is returned here
// in its Answers. Only a return or an error from the one that was called, or from the bus
// when that one cannot answer, is taken for it.
func (c *Conn) Call(m *Message) (uint32, error) {
	if m.Destination != Bus && !strings.HasPrefix(m.Destination, ":") {
		return 0, fmt.Errorf("a call to %q, which others could answer for", m.Destination)
	}
	m.Type = MethodCall
	// It is noted before it is sent: the answer can be read before Write returns.
	serial := c.serial + 1
	c.mutex.Lock()
	c.pending[serial] = m.Destination
	c.mutex.Unlock()
	return serial, c.Send(m)
}

// Send sends the answer to a call that was read. A call of one's own is made with Call.
func (c *Conn) Send(m *Message) error {
	c.serial++
	m.Serial = c.serial
	data, err := m.marshal()
	if err != nil {
		return err
	}
	_, err = c.socket.Write(data)
	return err
}

// Read waits for the next method call, signal or answer to a Call. Every other return and
// error is dropped, as is what is malformed or too large. After an error the connection is of
// no more use.
func (c *Conn) Read() (*Message, error) {
	for {
		m, err := readMessage(c.in)
		if err != nil {
			return nil, err
		}
		switch m.Type {
		case MethodCall, Signal:
			return m, nil
		case MethodReturn, Error:
			if c.answers(m) {
				return m, nil
			}
		}
	}
}

// answers reports whether m is the answer to a call that waits, and marks it as that.
func (c *Conn) answers(m *Message) bool {
	c.mutex.Lock()
	defer c.mutex.Unlock()
	callee, waits := c.pending[m.replySerial]
	if !waits || m.Sender != callee && m.Sender != Bus {
		return false
	}
	delete(c.pending, m.replySerial)
	m.Answers = m.replySerial
	return true
}

// Close gives up the connection.
func (c *Conn) Close() error { return c.socket.Close() }
