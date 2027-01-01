// SPDX-License-Identifier: GPL-3.0-or-later

package portal

import (
	"strings"
	"testing"

	"mgem/helpers/internal/dbus"
)

const made = "org.a.Made"

func call(member, signature string) *dbus.Message {
	return &dbus.Message{Type: dbus.MethodCall, Serial: 1, Path: Path, Interface: made, Member: member,
		Signature: signature, Sender: ":1.2"}
}

func TestCallsThatAreNone(t *testing.T) {
	p := &Part{Methods: map[string]Method{"Ask": {Interface: made, Takes: "s"}}}
	elsewhere, other, unnamed := call("Ask", "s"), call("Ask", "s"), call("Ask", "s")
	elsewhere.Path, other.Interface, unnamed.Interface = "/a", "org.a.B", ""
	for _, one := range []struct {
		call *dbus.Message
		want string
	}{
		{call("Ask", "s"), ""}, {unnamed, ""}, {elsewhere, "UnknownMethod"}, {other, "UnknownMethod"},
		{call("Quit", ""), "UnknownMethod"}, {call("Ask", ""), "InvalidArgs"}, {call("Ask", "ss"), "InvalidArgs"},
	} {
		if got, _ := p.wrong(one.call); got != one.want {
			t.Errorf("%+v: %q, not %q", one.call, got, one.want)
		}
	}
}

func TestEventsOfWindows(t *testing.T) {
	changes := 0
	events := "workspace>>2\nopenwindow>>a,1,kitty,sh\nwindowtitle>>a\nclosewindow>>a\n"
	follow(strings.NewReader(events), func() { changes++ })
	if changes != 2 {
		t.Errorf("%d changes", changes)
	}
	follow(strings.NewReader(events), nil)
}
