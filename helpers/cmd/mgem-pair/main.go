// SPDX-License-Identifier: GPL-3.0-or-later

// Command mgem-pair pairs with one Bluetooth device: mgem-pair OBJECT, its path on the bus.
// It prints what BlueZ asks, a JSON object with an "id", a "kind" and a "code" on each line.
// An answer is a line with the id, a space and the text; one for an earlier question does not
// count. It ends with 0 when the device is paired, and gives up when its input is closed.
// BlueZ asks it also about what other devices begin when nobody else is there to ask, and all
// of that is refused.
package main

import (
	"bufio"
	"bytes"
	"errors"
	"fmt"
	"io"
	"os"
	"time"

	"mgem/helpers/internal/dbus"
)

const bluezName = "org.bluez"

// A test shortens these.
var (
	// How long BlueZ may take to take the agent.
	registerTime = 5 * time.Second
	// A minute and a half to pair: some devices want a code typed.
	pairTime = 90 * time.Second
)

func main() {
	if err := run(os.Args[1:], os.Stdin, os.Stdout); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}

// run returns nil when the device is paired.
func run(arguments []string, in io.Reader, out io.Writer) error {
	if len(arguments) != 1 || !dbus.ObjectPath(arguments[0]).Valid() {
		return errors.New("usage: mgem-pair OBJECT, the path of a device on the bus")
	}
	bus, err := dbus.System()
	if err != nil {
		return err
	}
	defer bus.Close()
	return pair(bus, dbus.ObjectPath(arguments[0]), in, out)
}

// pair registers an agent, asks BlueZ to pair and serves the agent until that has ended.
func pair(bus *dbus.Conn, device dbus.ObjectPath, in io.Reader, out io.Writer) error {
	bluez, err := bus.Owner(bluezName)
	if err != nil {
		return err
	}
	registering, err := bus.Call(&dbus.Message{
		Destination: bluez, Path: "/org/bluez", Interface: "org.bluez.AgentManager1", Member: "RegisterAgent",
		Body: []any{agentPath, "KeyboardDisplay"},
	})
	if err != nil {
		return err
	}
	messages, lines := make(chan *dbus.Message), make(chan string)
	lost := make(chan error, 1)
	go read(bus, messages, lost)
	go readLines(in, lines)

	a := &agent{device: device, bluez: bluez, out: unblocked(out)}
	var pairing uint32
	deadline := time.After(registerTime)
	for {
		var replies []*dbus.Message
		select {
		case m := <-messages:
			switch {
			case m.Type == dbus.MethodCall:
				replies = a.called(m)
			// A signal, which nothing here waits for.
			case m.Answers == 0:
			case m.Answers == registering:
				if err := m.Err(); err != nil {
					return err
				}
				pairing, err = bus.Call(&dbus.Message{
					Destination: bluez, Path: device, Interface: "org.bluez.Device1", Member: "Pair",
				})
				if err != nil {
					return err
				}
				deadline = time.After(pairTime)
			case m.Answers == pairing:
				return m.Err()
			}
		case line, open := <-lines:
			if !open {
				return errors.New("given up")
			}
			replies = []*dbus.Message{a.answered(line)}
		case err := <-lost:
			return fmt.Errorf("the system bus: %w", err)
		case <-deadline:
			return errors.New("BlueZ did not answer in time")
		}
		for _, reply := range replies {
			if reply == nil {
				continue
			}
			if err := bus.Send(reply); err != nil {
				return err
			}
		}
	}
}

// queue takes lines for a writer that may not read them, and never makes its caller wait.
type queue chan []byte

// unblocked returns a writer that passes on to out in the background. When out has stopped
// reading and many lines wait, the oldest is dropped: only the newest can still be answered.
// One goroutine at a time may write to it.
func unblocked(out io.Writer) io.Writer {
	q := make(queue, 16)
	go func() {
		for line := range q {
			out.Write(line)
		}
	}()
	return q
}

func (q queue) Write(line []byte) (int, error) {
	kept := bytes.Clone(line)
	for {
		select {
		case q <- kept:
			return len(line), nil
		default:
		}
		// Full. What waits longest makes room, unless it has just been taken.
		select {
		case <-q:
		default:
		}
	}
}

func read(bus *dbus.Conn, messages chan<- *dbus.Message, lost chan<- error) {
	for {
		m, err := bus.Read()
		if err != nil {
			lost <- err
			return
		}
		messages <- m
	}
}

// readLines sends each whole line of the input, and closes the channel at its end or at a
// line too long to be an answer.
func readLines(in io.Reader, lines chan<- string) {
	defer close(lines)
	reader := bufio.NewReaderSize(in, 256)
	for {
		line, err := reader.ReadSlice('\n')
		if err != nil {
			return
		}
		lines <- string(line[:len(line)-1])
	}
}
