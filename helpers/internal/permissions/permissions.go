// SPDX-License-Identifier: GPL-3.0-or-later

// Package permissions reads and changes what the desktop portal keeps of the person's answers: a
// store with tables, whose entries have for each program, by its ID, a list of words.
package permissions

import (
	"fmt"

	"mgem/helpers/internal/dbus"
)

// Name is what the bus knows the store by.
const Name = "org.freedesktop.impl.portal.PermissionStore"

const (
	path     = dbus.ObjectPath("/org/freedesktop/impl/portal/PermissionStore")
	notFound = "org.freedesktop.portal.Error.NotFound"
)

// Store is a connection to it.
type Store struct {
	bus   *dbus.Conn
	owner string
}

// Open connects to the store, which the bus starts where it does not run.
func Open() (*Store, error) {
	bus, err := dbus.Session()
	if err != nil {
		return nil, err
	}
	owner, err := bus.Owner(Name)
	if err != nil {
		bus.Close()
		return nil, err
	}
	return &Store{bus, owner}, nil
}

// Close gives up the connection.
func (s *Store) Close() { s.bus.Close() }

// request calls the store. Its answer is nil where it has nothing of that name.
func (s *Store) request(member string, arguments ...any) (*dbus.Message, error) {
	reply, err := s.bus.Request(&dbus.Message{Destination: s.owner, Path: path, Interface: Name,
		Member: member, Body: arguments})
	if reply != nil && reply.ErrorName == notFound {
		return nil, nil
	}
	return reply, err
}

// wordsOf returns the list of words that is the whole answer, or nothing where the store has nothing.
func wordsOf(reply *dbus.Message, err error) ([]string, error) {
	if err != nil || reply == nil {
		return nil, err
	}
	if reply.Signature != "as" {
		return nil, unexpected(reply)
	}
	return reply.Body[0].([]string), nil
}

func unexpected(reply *dbus.Message) error {
	return fmt.Errorf("the store of permissions has answered with %q", reply.Signature)
}

// Of returns what an entry has for a program, or nothing where that has never been set.
func (s *Store) Of(table, entry, program string) ([]string, error) {
	return wordsOf(s.request("GetPermission", table, entry, program))
}

// Set keeps something for a program in an entry, which is made where it is missing.
func (s *Store) Set(table, entry, program string, words ...string) error {
	_, err := s.request("SetPermission", table, true, entry, program, words)
	return err
}

// Forget takes away what an entry has for a program, if it has anything.
func (s *Store) Forget(table, entry, program string) error {
	_, err := s.request("DeletePermission", table, entry, program)
	return err
}

// ForgetAll takes away what all entries of a table have for a program.
func (s *Store) ForgetAll(table, program string) error {
	entries, err := s.Entries(table)
	for _, entry := range entries {
		if err = s.Forget(table, entry, program); err != nil {
			break
		}
	}
	return err
}

// Entries returns the names of all that is in a table.
func (s *Store) Entries(table string) ([]string, error) {
	return wordsOf(s.request("List", table))
}

// All returns what an entry has for every program, by their IDs.
func (s *Store) All(table, entry string) (map[string][]string, error) {
	reply, err := s.request("Lookup", table, entry)
	if err != nil || reply == nil {
		return nil, err
	}
	values, err := reply.Plain()
	if err != nil {
		return nil, err
	}
	if reply.Signature != "a{sas}v" {
		return nil, unexpected(reply)
	}
	all := map[string][]string{}
	for program, list := range values[0].(map[string]any) {
		words := []string{}
		for _, word := range list.([]any) {
			words = append(words, word.(string))
		}
		all[program] = words
	}
	return all, nil
}

// Watch calls changed after each change in the store, until the bus is gone.
func Watch(changed func()) error {
	bus, err := dbus.Session()
	if err != nil {
		return err
	}
	defer bus.Close()
	if _, err := bus.Request(&dbus.Message{Destination: dbus.Bus, Path: "/org/freedesktop/DBus", Interface: dbus.Bus,
		Member: "AddMatch", Body: []any{"type='signal',sender='" + Name + "',member='Changed'"}}); err != nil {
		return err
	}
	// What changed before this is told of, too.
	changed()
	for {
		m, err := bus.Read()
		if err != nil {
			return err
		}
		if m.Type == dbus.Signal && m.Path == path && m.Member == "Changed" {
			changed()
		}
	}
}
