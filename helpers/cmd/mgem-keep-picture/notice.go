// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"path/filepath"
	"time"

	"mgem/helpers/internal/dbus"
)

const (
	noticesName = "org.freedesktop.Notifications"
	noticesPath = dbus.ObjectPath("/org/freedesktop/Notifications")
)

// waits is how long a click on the notice still opens the picture. It can be in the list of notices
// for longer, and then only says where the picture is.
const waits = 10 * time.Minute

// tell shows a notice. With "opens" it can be clicked, and tell waits for that and returns whether it was.
func tell(title, text string, opens bool) (bool, error) {
	bus, err := dbus.Session()
	if err != nil {
		return false, err
	}
	defer bus.Close()
	owner, err := bus.Owner(noticesName)
	if err != nil {
		return false, err
	}
	actions := []string{}
	if opens {
		actions = []string{"default", "Open"}
	}
	reply, err := bus.Request(&dbus.Message{Destination: owner, Path: noticesPath, Interface: noticesName, Member: "Notify",
		Body: []any{"Screenshot", uint32(0), "mgem-screenshot", title, text, actions,
			dbus.Dict{"desktop-entry": "mgem-screenshot"}, int32(-1)}})
	if err != nil || reply.Signature != "u" || len(actions) == 0 {
		return false, err
	}
	clicked := make(chan bool, 1)
	go func() { clicked <- wasClicked(bus, owner, reply.Body[0].(uint32)) }()
	select {
	case found := <-clicked:
		return found, nil
	case <-time.After(waits):
		return false, nil
	}
}

// reader is what wasClicked needs of a dbus.Conn.
type reader interface {
	Read() (*dbus.Message, error)
}

// wasClicked waits until a notice was clicked or is closed, or until the bus is gone.
func wasClicked(bus reader, owner string, id uint32) bool {
	for {
		m, err := bus.Read()
		if err != nil {
			return false
		}
		if m.Type != dbus.Signal || m.Sender != owner || m.Interface != noticesName {
			continue
		}
		switch {
		case m.Member == "ActionInvoked" && m.Signature == "us" && m.Body[0] == id:
			return true
		case m.Member == "NotificationClosed" && m.Signature == "uu" && m.Body[0] == id:
			return false
		}
	}
}

// words returns the title and the text of the notice.
func words(kept outcome) (string, string) {
	switch {
	case kept.unsaved != nil && kept.uncopied != nil:
		return "No picture", kept.unsaved.Error() + "."
	case kept.unsaved != nil:
		return "Picture not saved", kept.unsaved.Error() + ". It is copied, and can be pasted."
	}
	place := filepath.Base(kept.path) + " is in " + filepath.Dir(kept.path)
	if kept.uncopied != nil {
		return "Picture saved", place + ". It could not be copied."
	}
	return "Picture saved and copied", place + "."
}
