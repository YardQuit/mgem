// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"time"

	"mgem/helpers/internal/dbus"
)

const fprintName = "net.reactivated.Fprint"

// How often, and how long apart, a reader that is taken is asked for again.
const (
	seekTries = 20
	seekPause = 2 * time.Second
)

// seek begins a check for a finger if there are stored ones and the reader is free. While fprintd
// does not answer nothing begins, and the password is enough.
func (r *request) seek(tries int) {
	if !r.wantsFinger() {
		return
	}
	a := r.agent
	a.find(fprintName, func(fprintd string) {
		if fprintd == "" {
			return
		}
		ask := func(path dbus.ObjectPath, kind, member string, body []any, then func(*dbus.Message)) {
			a.call(dbus.Message{Destination: fprintd, Path: path, Interface: fprintName + "." + kind, Member: member, Body: body}, then)
		}
		mine := []any{""}
		ask("/net/reactivated/Fprint/Manager", "Manager", "GetDefaultDevice", nil, func(m *dbus.Message) {
			device, ok := result[dbus.ObjectPath](m)
			if !ok {
				return
			}
			ask(device, "Device", "ListEnrolledFingers", mine, func(m *dbus.Message) {
				if stored, _ := result[[]string](m); len(stored) == 0 || !r.wantsFinger() {
					return
				}
				ask(device, "Device", "Claim", mine, func(m *dbus.Message) {
					if m.Err() != nil {
						// Such as by the check of an earlier request, which nobody can end.
						if tries > 1 {
							a.after(seekPause, func() { r.seek(tries - 1) })
						}
						return
					}
					ask(device, "Device", "Release", nil, func(m *dbus.Message) {
						if m.Err() == nil && r.wantsFinger() {
							r.start(true)
							a.show()
						}
					})
				})
			})
		})
	})
}
