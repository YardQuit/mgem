// SPDX-License-Identifier: GPL-3.0-or-later

package main

// A Flatpak asks the desktop portal to be started at login, and the portal writes the file in
// the autostart folder itself, without asking the person unless the permission it has stored
// for the program says "ask".

import (
	"cmp"
	"regexp"
	"strings"

	"mgem/helpers/internal/dbus"
	"mgem/helpers/internal/desktop"
	"mgem/helpers/internal/shown"
)

const (
	storeName = "org.freedesktop.impl.portal.PermissionStore"
	storePath = dbus.ObjectPath("/org/freedesktop/impl/portal/PermissionStore")
	// table is the store's table of the permissions to run in the background, and its one entry.
	table = "background"
)

// validID is what Flatpak takes for the ID of a program.
var validID = regexp.MustCompile(`^[A-Za-z_][A-Za-z0-9_-]*(\.[A-Za-z_][A-Za-z0-9_-]*){2,}$`)

// appID returns the ID of the Flatpak that an autostart file of this stem is for, or nothing.
// The file is anyone's, so what it says counts only where its own name says it too, as the
// names that Flatpak and the portal give do, so it cannot name a program of another name.
// X-XDP-Autostart alone is not taken: the portal writes it for other programs too, which it
// never asks.
func appID(stem string, file desktop.Entry) string {
	id := file.Value("X-Flatpak")
	if len(id) <= 255 && validID.MatchString(id) && (stem == id || strings.HasPrefix(stem, id+".")) {
		return id
	}
	return ""
}

// forbidden reports whether the program of this ID, if any, may not run in the background.
func forbidden(id string) bool {
	leave := leaveOf(id)
	defer leave.close()
	return leave.value == "no"
}

func flatpakID(one *found) string { return appID(stem(one.name), one.file) }

// title returns the name of a program as it is shown.
func (one *found) title() string {
	return cmp.Or(shown.Text(one.file.Value("Name"), longestName, 1), shown.Text(stem(one.name), longestName, 1))
}

// permissions is a connection to the store of the portal's permissions.
type permissions struct {
	bus   *dbus.Conn
	owner string
}

func openPermissions() (*permissions, error) {
	bus, err := dbus.Session()
	if err != nil {
		return nil, err
	}
	owner, err := bus.Owner(storeName)
	if err != nil {
		bus.Close()
		return nil, err
	}
	return &permissions{bus, owner}, nil
}

func (p *permissions) request(member string, arguments ...any) (*dbus.Message, error) {
	return p.bus.Request(&dbus.Message{Destination: p.owner, Path: storePath, Interface: storeName,
		Member: member, Body: arguments})
}

// of returns "yes", "no" or "ask", as the portal takes it, or nothing where nothing is stored.
func (p *permissions) of(id string) (string, error) {
	reply, err := p.request("GetPermission", table, table, id)
	if reply != nil && reply.ErrorName == "org.freedesktop.portal.Error.NotFound" {
		return "", nil
	}
	if err != nil {
		return "", err
	}
	if reply.Signature == "as" {
		if values := reply.Body[0].([]string); len(values) == 1 {
			return values[0], nil
		}
	}
	return "", nil
}

// leave is one program's permission to run in the background, as it was found.
type leave struct {
	id    string
	store *permissions
	value string
	// err is why it could not be read or set.
	err error
}

// leaveOf reads the permission of a program. Of no ID there is none to read, and setting it
// does nothing.
func leaveOf(id string) *leave {
	l := &leave{id: id}
	if id == "" {
		return l
	}
	if l.store, l.err = openPermissions(); l.err == nil {
		l.value, l.err = l.store.of(id)
	}
	return l
}

// set stores a permission. Where it could not be read it is not written either: it might
// have been "no".
func (l *leave) set(value string) {
	if l.id != "" && l.err == nil {
		_, l.err = l.store.request("SetPermission", table, true, table, l.id, []string{value})
	}
}

// why says what went wrong with the store, as it is shown.
func (l *leave) why() string {
	return "the desktop portal's permissions could not be reached (" + shown.Text(l.err.Error(), longestCommand, 1) + ")."
}

func (l *leave) close() {
	if l.store != nil {
		l.store.bus.Close()
	}
}

// portalSays returns, by stem, what there is to say of the Flatpaks among all: "forbidden"
// for one that may not run in the background, "open" for one that is off and could have the
// portal switch it on again, which another Off may mend. Of a program that is off, uses the
// portal and is not asked by it, "unasked".
func portalSays(all map[string]*found) map[string]string {
	said := map[string]string{}
	var store *permissions
	var err error
	for stem, one := range all {
		id := flatpakID(one)
		if id == "" {
			if !one.on && one.file.Value("X-Flatpak") == "" && one.file.Value("X-XDP-Autostart") != "" {
				said[stem] = "unasked"
			}
			continue
		}
		if store == nil && err == nil {
			if store, err = openPermissions(); err == nil {
				defer store.bus.Close()
			}
		}
		var value string
		// A store that has once failed to answer is not asked again, which could take long.
		if err == nil {
			value, err = store.of(id)
		}
		switch {
		case value == "no":
			said[stem] = "forbidden"
		case !one.on && value != "ask":
			said[stem] = "open"
		}
	}
	return said
}

// otherOff reports whether another file than the one of this name keeps the program with
// this ID from starting.
func (f folders) otherOff(id, name string) bool {
	if id == "" {
		return false
	}
	all, err := f.all()
	if err != nil {
		return true
	}
	for _, one := range all {
		if one.name != name && !one.on && flatpakID(one) == id {
			return true
		}
	}
	return false
}
