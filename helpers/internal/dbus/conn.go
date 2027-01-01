// SPDX-License-Identifier: GPL-3.0-or-later

// Package dbus is as much of D-Bus as MGEM's helpers need: a connection to one of the two
// buses, and messages whose arguments are of the types that Message.Body names. It reads
// strictly and starts no goroutines.
//
// A program calls with Conn.Call and reads with Conn.Read in one loop, which gives it both
// the calls made to it and the answers to its own. Conn.Ask and Conn.Owner read for themselves
// and drop what else arrives, so they cannot be used once a goroutine reads: ask for what is
// needed first. Read has taken the arguments of a call apart before the program sees it, unless
// Conn.Wanted says no, so look at its Sender, Path, Interface and Member, and then at its
// Signature, before its Body.
package dbus

import (
	"bufio"
	"cmp"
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

// How long the bus may take to let a program in, and others to answer where Conn.Patience is not set. A test shortens
// it.
var startTime = 5 * time.Second

// Conn is a connection to a bus. One goroutine may read while another one calls and sends.
type Conn struct {
	// MaxBody is how large the body of a message may be, in bytes. A larger one is read past,
	// and a call that was is refused. It is set before the first Read.
	MaxBody int
	// Wanted says of a call or a signal, by all but its Body, whether the arguments are to be
	// taken apart; one it says no to is read with a nil Body. All are when it is nil. It is set
	// before the first Read and called by whoever reads.
	Wanted func(*Message) bool
	// Patience is how long Ask, Owner and Request wait for an answer, five seconds unless it is set.
	Patience time.Duration

	socket net.Conn
	in     *bufio.Reader
	// end is when the time is up for all that is asked, if it is set.
	end time.Time

	mutex  sync.Mutex
	serial uint32
	// pending has, for each call that waits for its answer, who was called.
	pending map[uint32]string
}

// System connects to the system bus, or to the one that DBUS_SYSTEM_BUS_ADDRESS names. A
// program that runs as root, or with more rights than who started it, must not use it as it
// is: whoever set the variable would choose what the program takes for the system.
func System() (*Conn, error) {
	return SystemUntil(time.Time{})
}

// SystemUntil connects as System does, for a program that has until end for all it wants to know, however many steps
// that takes: logging in, Ask, Owner and Request wait no longer, whatever Patience says.
func SystemUntil(end time.Time) (*Conn, error) {
	address := os.Getenv("DBUS_SYSTEM_BUS_ADDRESS")
	if address == "" {
		address = "unix:path=/run/dbus/system_bus_socket"
	}
	return dial("the system bus", address, end)
}

// Session connects to the bus of the person's session, by DBUS_SESSION_BUS_ADDRESS or, without
// that, where systemd has it.
func Session() (*Conn, error) {
	address := os.Getenv("DBUS_SESSION_BUS_ADDRESS")
	if address == "" {
		address = "unix:path=" + os.Getenv("XDG_RUNTIME_DIR") + "/bus"
	}
	return dial("the session bus", address, time.Time{})
}

func dial(name, address string, end time.Time) (*Conn, error) {
	path, err := socketPath(address)
	if err != nil {
		return nil, err
	}
	socket, err := net.Dial("unix", path)
	if err != nil {
		return nil, err
	}
	c, err := open(socket, end)
	if err != nil {
		socket.Close()
		return nil, fmt.Errorf("%s: %w", name, err)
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
	return &Conn{MaxBody: maxBody, socket: socket, in: bufio.NewReader(socket), pending: map[uint32]string{}}
}

// open logs in on a new connection and takes a name on the bus.
func open(socket net.Conn, end time.Time) (*Conn, error) {
	c := newConn(socket)
	c.end = end
	// A bus that says nothing must not keep the program for ever.
	if err := socket.SetDeadline(c.limit()); err != nil {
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
	if _, err := c.ask("Hello"); err != nil {
		return nil, err
	}
	return c, socket.SetDeadline(time.Time{})
}

// limit returns until when an answer to what is asked now is waited for.
func (c *Conn) limit() time.Time {
	if !c.end.IsZero() {
		return c.end
	}
	return time.Now().Add(cmp.Or(c.Patience, startTime))
}

// Ask calls a method of the bus itself and returns the one string that it answers with. It is
// for the start of a program, before any goroutine calls Read: whatever else arrives meanwhile
// is dropped.
func (c *Conn) Ask(member string, arguments ...any) (string, error) {
	if err := c.socket.SetReadDeadline(c.limit()); err != nil {
		return "", err
	}
	reply, err := c.ask(member, arguments...)
	if err != nil {
		return "", err
	}
	if reply.Signature != "s" {
		return "", errors.New("the bus did not answer " + member + " with a string")
	}
	return reply.Body[0].(string), c.socket.SetReadDeadline(time.Time{})
}

// ask calls the bus itself and waits for the answer, as request does.
func (c *Conn) ask(member string, arguments ...any) (*Message, error) {
	return c.request(&Message{Destination: Bus, Path: "/org/freedesktop/DBus", Interface: Bus, Member: member, Body: arguments})
}

// Request sends a method call, as Call does, and waits no longer than Patience for its answer,
// which it returns together with the error that the answer says, if it is one. It reads for
// itself and drops what else arrives, as Ask does. After an error that is not an answer the
// connection is of no more use.
func (c *Conn) Request(m *Message) (*Message, error) {
	if err := c.socket.SetReadDeadline(c.limit()); err != nil {
		return nil, err
	}
	reply, err := c.request(m)
	if reply == nil {
		return nil, err
	}
	return reply, cmp.Or(err, c.socket.SetReadDeadline(time.Time{}))
}

func (c *Conn) request(m *Message) (*Message, error) {
	call, err := c.Call(m)
	if err != nil {
		return nil, err
	}
	for {
		m, err := c.Read()
		if err != nil {
			return nil, err
		}
		if m.Answers == call {
			return m, m.Err()
		}
	}
}

// Owner returns the unique name of the program that has a name, after starting it where the
// bus knows how. Calls go to that name, so that only that program can answer them. It is for
// the start of a program, as Ask is.
func (c *Conn) Owner(name string) (string, error) {
	if err := c.socket.SetReadDeadline(c.limit()); err != nil {
		return "", err
	}
	// Where the bus cannot start it, it may be running all the same, so its refusal does not count.
	if reply, err := c.ask("StartServiceByName", name, uint32(0)); err != nil && reply == nil {
		return "", err
	}
	return c.Ask("GetNameOwner", name)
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
	err := c.Send(m)
	return m.Serial, err
}

// Send sends the answer to a call that was read, or a signal. A call of one's own is made with
// Call.
func (c *Conn) Send(m *Message) error {
	c.mutex.Lock()
	c.serial++
	m.Serial = c.serial
	if m.Type == MethodCall {
		// It is noted before it is sent: the answer can be read before Write returns.
		c.pending[m.Serial] = m.Destination
	}
	c.mutex.Unlock()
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
		m, err := readMessage(c.in, c.MaxBody, c.refuseLarge, c.wants)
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

// wants reports whether the arguments of a message are to be taken apart.
func (c *Conn) wants(m *Message) bool {
	isAnswer := m.Type == MethodReturn || m.Type == Error
	return isAnswer || c.Wanted == nil || c.Wanted(m)
}

// refuseLarge tells the caller of a call that was too large, who would wait for an answer.
func (c *Conn) refuseLarge(m *Message) {
	if m.Type == MethodCall {
		if reply := m.Refuse("org.freedesktop.DBus.Error.LimitsExceeded", "The message is too large"); reply != nil {
			// That the connection is gone is seen by the next Read.
			c.Send(reply)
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
