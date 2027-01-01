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
	p := &Part{Methods: map[string]Method{"Ask": {Interface: made, Takes: "s"}, "Close": Close,
		"Secret": {Interface: made, Guarded: true}}}
	closing := call("Close", "")
	closing.Path, closing.Interface = "/request/1", requestInterface
	elsewhere, other, unnamed := call("Ask", "s"), call("Ask", "s"), call("Ask", "s")
	elsewhere.Path, other.Interface, unnamed.Interface = "/a", "org.a.B", ""
	for _, one := range []struct {
		call    *dbus.Message
		trusted bool
		want    string
	}{
		{call("Ask", "s"), false, ""}, {unnamed, false, ""}, {elsewhere, true, "UnknownMethod"},
		{other, true, "UnknownMethod"}, {call("Quit", ""), true, "UnknownMethod"},
		{call("Ask", ""), true, "InvalidArgs"}, {call("Ask", "ss"), true, "InvalidArgs"},
		{call("Secret", ""), true, ""}, {call("Secret", ""), false, "AccessDenied"},
		{closing, true, ""}, {closing, false, "AccessDenied"}, {call("Close", ""), true, "UnknownMethod"},
	} {
		if got, _ := p.wrong(asked{one.call, one.trusted}); got != one.want {
			t.Errorf("%+v: %q, not %q", one.call, got, one.want)
		}
	}
}

// What came before the portal went is taken before that is said.
func TestThePortalGoes(t *testing.T) {
	var got []string
	p := &Part{Methods: map[string]Method{"Ask": {Interface: made}}, Gone: func() { got = append(got, "gone") }}
	p.Take = func(calls []*dbus.Message) {
		for range calls {
			got = append(got, "call")
		}
	}
	one, gone := asked{Message: call("Ask", "")}, asked{Message: &dbus.Message{Type: dbus.Signal}}
	p.take([]asked{one, one, gone, one})
	if all := strings.Join(got, " "); all != "call call gone call" {
		t.Error(all)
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

func TestWhatAProgramIsCalled(t *testing.T) {
	for id, want := range map[string]string{
		"org.a.B-c_1": "org.a.B-c_1", "": "A program", "a b": "A program", "a\nb": "A program",
		"<b>": "A program", "a\u202eb": "A program", "%1": "A program", strings.Repeat("a", 256): "A program",
	} {
		if got := Called(id); got != want {
			t.Errorf("%q is called %q", id, got)
		}
	}
}
