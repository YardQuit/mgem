// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"bytes"
	"errors"
	"fmt"
	"strings"
	"time"

	"mgem/helpers/internal/dbus"
)

// What UDisks, the system's disk service, knows about the drives.

const (
	service = "org.freedesktop.UDisks2"
	root    = "/org/freedesktop/UDisks2"
)

// How long UDisks may take to answer. A drive that has to spin up can take several seconds. A
// test shortens it.
var patience = 30 * time.Second

// maxAnswer is how large the list of everything UDisks knows may be, in bytes.
const maxAnswer = 16 << 20

var errMissing = errors.New(
	"UDisks is not installed or cannot start. Homeport needs it; the package is often called udisks2.")

// objects is every object of UDisks: path, then interface without its common prefix (such as
// Block), then property.
type objects map[string]map[string]properties

// properties are those of one interface of an object. One that is absent or of another type
// reads as empty, and so does every property of an interface that the object lacks.
type properties dbus.Dict

// text returns a text or an object path.
func (p properties) text(name string) string {
	switch value := p[name].(type) {
	case string:
		return value
	case dbus.ObjectPath:
		return string(value)
	}
	return ""
}

// object returns the object path of a property, or nothing for /, which UDisks uses for none.
func (p properties) object(name string) string {
	if path := p.text(name); path != "/" {
		return path
	}
	return ""
}

func (p properties) flag(name string) bool { return p[name] == true }

// count returns a whole number that is not negative, such as a size.
func (p properties) count(name string) uint64 {
	switch value := p[name].(type) {
	case uint64:
		return value
	case uint32:
		return uint64(value)
	case int32:
		return uint64(max(value, 0))
	}
	return 0
}

// path returns a file name, which UDisks sends as bytes ending in a zero.
func (p properties) path(name string) string {
	value, _ := p[name].([]byte)
	return fileName(value)
}

// paths returns a list of file names.
func (p properties) paths(name string) []string {
	values, _ := p[name].([][]byte)
	names := []string{}
	for _, value := range values {
		names = append(names, fileName(value))
	}
	return names
}

func fileName(value []byte) string {
	name, _, _ := bytes.Cut(value, []byte{0})
	return string(name)
}

// readObjects asks UDisks for all its objects, after starting it where the bus knows how.
func readObjects() (objects, error) {
	failed := func(err error) error { return fmt.Errorf("UDisks did not answer: %w", err) }
	bus, err := dbus.System()
	if err != nil {
		return nil, failed(err)
	}
	defer bus.Close()
	bus.MaxBody = maxAnswer

	messages, lost := make(chan *dbus.Message), make(chan error, 1)
	done := make(chan struct{})
	defer close(done)
	go func() {
		for {
			m, err := bus.Read()
			if err != nil {
				lost <- err
				return
			}
			select {
			case messages <- m:
			case <-done:
				return
			}
		}
	}()
	late := time.After(patience)
	// ask returns the answer to a call, which may be an error.
	ask := func(call *dbus.Message) (*dbus.Message, error) {
		serial, err := bus.Call(call)
		if err != nil {
			return nil, failed(err)
		}
		for {
			select {
			case m := <-messages:
				if m.Answers == serial {
					return m, nil
				}
			case err := <-lost:
				return nil, failed(err)
			case <-late:
				return nil, failed(fmt.Errorf("no answer in %v", patience))
			}
		}
	}
	askBus := func(member string, arguments ...any) (*dbus.Message, error) {
		return ask(&dbus.Message{Destination: dbus.Bus, Path: "/org/freedesktop/DBus", Interface: dbus.Bus,
			Member: member, Body: arguments})
	}

	// Where the bus cannot start it, it may be running all the same, so a refusal does not count.
	if _, err := askBus("StartServiceByName", service, uint32(0)); err != nil {
		return nil, err
	}
	// The call goes to the one that has the name now, so that only that one can answer it.
	owner, err := askBus("GetNameOwner", service)
	if err != nil {
		return nil, err
	}
	if owner.Type == dbus.Error {
		return nil, refusal(owner)
	}
	if owner.Signature != "s" {
		return nil, failed(errors.New("the bus did not say who it is"))
	}
	reply, err := ask(&dbus.Message{Destination: owner.Body[0].(string), Path: root,
		Interface: "org.freedesktop.DBus.ObjectManager", Member: "GetManagedObjects"})
	if err != nil {
		return nil, err
	}
	if reply.Type == dbus.Error {
		return nil, refusal(reply)
	}
	if reply.Signature != "a{oa{sa{sv}}}" {
		return nil, failed(errors.New("its answer is of another kind"))
	}
	return fromBus(reply.Body[0].(dbus.Objects)), nil
}

// refusal says what an error of the bus or of UDisks means for the person.
func refusal(reply *dbus.Message) error {
	switch reply.ErrorName {
	// The bus has never heard of it, or is not able to start it.
	case "org.freedesktop.DBus.Error.ServiceUnknown", "org.freedesktop.DBus.Error.NameHasNoOwner":
		return errMissing
	}
	return fmt.Errorf("UDisks did not answer: %w", reply.Err())
}

func fromBus(all dbus.Objects) objects {
	found := objects{}
	for path, interfaces := range all {
		short := map[string]properties{}
		for name, values := range interfaces {
			short[strings.TrimPrefix(name, service+".")] = properties(values)
		}
		found[string(path)] = short
	}
	return found
}
