// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"encoding/json"
	"fmt"
	"io"
	"slices"
	"strings"
	"time"

	"mgem/helpers/internal/permissions"
	"mgem/helpers/internal/sharing"
)

// program is what one may do, as it is printed.
type program struct {
	ID     string  `json:"id"`
	Leaves []leave `json:"leaves"`
}

// leave is one thing that it may or may not do.
type leave struct {
	Kind    string   `json:"kind"`
	Value   string   `json:"value"`
	Choices []string `json:"choices"`
}

// entries returns where in the store a kind is kept.
func (k kind) entries(store *permissions.Store) ([]string, error) {
	if k.entry != "" {
		return []string{k.entry}, nil
	}
	return store.Entries(k.table)
}

// list returns what all programs may do, by their IDs.
func list() ([]program, error) {
	store, err := permissions.Open()
	if err != nil {
		return nil, err
	}
	defer store.Close()
	programs := []program{}
	for _, k := range kinds {
		entries, err := k.entries(store)
		if err != nil {
			return nil, err
		}
		values := map[string]string{}
		for _, entry := range entries {
			kept, err := store.All(k.table, entry)
			if err != nil {
				return nil, err
			}
			for id, words := range kept {
				if value := k.read(words); value != "" {
					values[id] = value
				}
			}
		}
		for id, value := range values {
			at := slices.IndexFunc(programs, func(one program) bool { return one.ID == id })
			if at < 0 {
				at = len(programs)
				programs = append(programs, program{ID: id})
			}
			programs[at].Leaves = append(programs[at].Leaves, leave{k.name, value, k.choices})
		}
	}
	slices.SortFunc(programs, func(one, other program) int { return strings.Compare(one.ID, other.ID) })
	return programs, nil
}

// set keeps a choice for the program with this ID.
func set(name, choice, id string) error {
	at := slices.IndexFunc(kinds, func(k kind) bool { return k.name == name })
	if at < 0 || !slices.Contains(kinds[at].choices, choice) {
		return fmt.Errorf("there is no %q for %q", choice, name)
	}
	k := kinds[at]
	if k.entry == "" && choice == yes {
		// It is there already, or is not ours to give.
		return nil
	}
	if k.name == "sharing" {
		// First, as the portal writes what it keeps of a sharing anew when that ends.
		if _, err := sharing.Ask(8*time.Second, sharing.EndOf, id); err != nil {
			return err
		}
	}
	store, err := permissions.Open()
	if err != nil {
		return err
	}
	defer store.Close()
	entries, err := k.entries(store)
	if err != nil {
		return err
	}
	for _, entry := range entries {
		old, err := store.Of(k.table, entry, id)
		if err != nil {
			return err
		}
		if words := k.write(choice, old); words != nil {
			err = store.Set(k.table, entry, id, words...)
		} else if old != nil {
			err = store.Forget(k.table, entry, id)
		}
		if err != nil {
			return err
		}
	}
	return nil
}

// settling is how long it is waited for more changes after one, since each list asks the store anew.
const settling = 50 * time.Millisecond

// follow prints the list now and after each change, until the input or the bus ends.
func follow(in io.Reader, out *json.Encoder) error {
	changes, ended := make(chan struct{}, 1), make(chan error, 2)
	go func() {
		io.Copy(io.Discard, in)
		ended <- nil
	}()
	go func() {
		ended <- permissions.Watch(func() {
			select {
			case changes <- struct{}{}:
			default: // The list that is to come has this one too.
			}
		})
	}()
	for {
		select {
		case err := <-ended:
			return err
		case <-changes:
		}
		programs, err := list()
		if err != nil {
			return err
		}
		if err := out.Encode(programs); err != nil {
			return err
		}
		time.Sleep(settling)
	}
}
