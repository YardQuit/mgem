// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"context"
	"fmt"

	"mgem/helpers/internal/dbus"
	"mgem/helpers/internal/portal"
)

// What the portal is told of a question that was answered: that the program may, or may not. It keeps both.
const (
	allowed = uint32(0)
	denied  = uint32(1)
)

// desk shows the questions.
type desk struct {
	*portal.Queue
	send func(*dbus.Message)
	// show puts a question to the person, as show does. A test has its own.
	show func(ctx context.Context, q question) (answer, error)
}

func newDesk(send func(*dbus.Message)) *desk {
	return &desk{Queue: portal.NewQueue(send), send: send, show: show}
}

// take answers a call, or puts its question with those that wait.
func (d *desk) take(m *dbus.Message) {
	if m.Member == "Close" {
		d.Close(m)
		return
	}
	id := m.Body[1].(string)
	q, err := read(m)
	if err != nil {
		d.send(portal.Refuse(m, id, err))
		return
	}
	d.Add(&portal.Question{Call: m, ID: id, Put: func(ctx context.Context) (*dbus.Message, bool, error) {
		given, err := d.show(ctx, q)
		if err != nil {
			return nil, false, err
		}
		switch given.Answer {
		case "allow":
			result, err := q.result(given.Chosen)
			return m.Reply(allowed, result), true, err
		case "deny":
			return m.Reply(denied, dbus.Dict{}), false, nil
		}
		return nil, false, fmt.Errorf("no answer: %q", given.Answer)
	}})
}
