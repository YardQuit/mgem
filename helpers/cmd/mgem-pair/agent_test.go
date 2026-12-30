// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"encoding/json"
	"reflect"
	"strings"
	"testing"

	"mgem/helpers/internal/dbus"
)

const (
	device = dbus.ObjectPath("/org/bluez/hci0/dev_AA")
	other  = dbus.ObjectPath("/org/bluez/hci0/dev_BB")
	bluez  = ":1.2"
)

func newAgent() (*agent, *strings.Builder) {
	out := &strings.Builder{}
	return &agent{device: device, bluez: bluez, out: out}, out
}

// call returns a call as BlueZ makes it.
func call(member string, body ...any) *dbus.Message {
	return &dbus.Message{
		Type: dbus.MethodCall, Serial: 5, Sender: bluez, Path: agentPath, Interface: agentInterface,
		Member: member, Signature: signatures[member], Body: body,
	}
}

// verdict says what became of the last of the replies.
func verdict(replies ...*dbus.Message) string {
	var reply *dbus.Message
	if len(replies) > 0 {
		reply = replies[len(replies)-1]
	}
	switch {
	case reply == nil:
		return "nothing"
	case reply.Type == dbus.Error:
		return reply.ErrorName
	default:
		return "yes"
	}
}

const (
	rejected = "org.bluez.Error.Rejected"
	unknown  = "org.freedesktop.DBus.Error.UnknownMethod"
	invalid  = "org.freedesktop.DBus.Error.InvalidArgs"
)

func TestWhatIsRefused(t *testing.T) {
	stranger := call("Cancel")
	stranger.Sender = ":1.66"
	nameless := call("RequestPinCode", device)
	nameless.Sender = ""
	elsewhere := call("RequestPinCode", device)
	elsewhere.Path = "/org/mgem"
	noInterface := call("RequestPinCode", device)
	noInterface.Interface = ""
	short := call("DisplayPinCode", device)
	short.Signature = "o"
	for _, one := range []struct {
		name, want string
		call       *dbus.Message
	}{
		{"one who is not BlueZ", rejected, stranger},
		{"no sender", rejected, nameless},
		{"another object", unknown, elsewhere},
		{"no interface", unknown, noInterface},
		{"a method that there is not", unknown, call("RequestEverything")},
		{"arguments that are missing", invalid, short},
		{"another device", rejected, call("RequestConfirmation", other, uint32(1))},
		{"the other side beginning", rejected, call("RequestAuthorization", device)},
		{"a service", rejected, call("AuthorizeService", device, "0000110b")},
	} {
		a, out := newAgent()
		if got := verdict(a.called(one.call)...); got != one.want || out.Len() > 0 || a.waiting != nil {
			t.Errorf("%s: %s, said %q", one.name, got, out)
		}
	}
}

// A new question refuses the one before it, whose answer could never be given.
func TestOneQuestionAtATime(t *testing.T) {
	for _, next := range []*dbus.Message{
		call("RequestPinCode", device),
		call("DisplayPasskey", device, uint32(1), uint16(0)),
		call("DisplayPinCode", device, "1"),
	} {
		a, _ := newAgent()
		a.called(call("RequestConfirmation", device, uint32(1)))
		replies := a.called(next)
		if len(replies) == 0 || verdict(replies[0]) != rejected {
			t.Errorf("%s: the old question was left", next.Member)
		}
	}
}

func TestNoReplyWanted(t *testing.T) {
	a, _ := newAgent()
	quiet := call("RequestAuthorization", device)
	quiet.Flags = 1
	if got := verdict(a.called(quiet)...); got != "nothing" {
		t.Error(got)
	}
}

func TestWords(t *testing.T) {
	a, out := newAgent()
	a.called(call("RequestConfirmation", device, uint32(4321)))
	a.called(call("DisplayPasskey", device, uint32(1234), uint16(2)))
	a.called(call("RequestPinCode", device))
	a.called(call("Cancel"))
	want := `{"id": 1, "kind": "confirm", "code": "004321"}
{"id": 2, "kind": "show", "code": "001234"}
{"id": 3, "kind": "pin", "code": ""}
{"id": 4, "kind": "none", "code": ""}
`
	if out.String() != want || a.waiting != nil {
		t.Errorf("said %q", out)
	}
}

// A string from outside stays within its own line and cannot be taken for another question.
func TestHostileCode(t *testing.T) {
	for _, code := range []string{"\n{\"id\": 9, \"kind\": \"confirm\"}", `"}`, "\u2028\u202e<&", strings.Repeat("9", 1<<16)} {
		a, out := newAgent()
		a.called(call("DisplayPinCode", device, code))
		var said struct {
			ID         int
			Kind, Code string
		}
		if strings.Count(out.String(), "\n") != 1 || json.Unmarshal([]byte(out.String()), &said) != nil ||
			said.Code != code || said.Kind != "show" {
			t.Errorf("%q: said %q", code, out)
		}
	}
}

func TestAnswers(t *testing.T) {
	for _, one := range []struct {
		method, text, want string
		body               []any
	}{
		{"RequestConfirmation", "yes", "yes", nil},
		{"RequestConfirmation", "no", rejected, nil},
		{"RequestConfirmation", "yes ", rejected, nil},
		{"RequestConfirmation", "", rejected, nil},
		{"RequestPinCode", "0000", "yes", []any{"0000"}},
		{"RequestPinCode", "a b", "yes", []any{"a b"}},
		{"RequestPinCode", "", rejected, nil},
		{"RequestPinCode", strings.Repeat("1", 17), rejected, nil},
		{"RequestPinCode", "1\x00", rejected, nil},
		{"RequestPinCode", "\xff", rejected, nil},
		{"RequestPasskey", "000042", "yes", []any{uint32(42)}},
		{"RequestPasskey", "1234567", rejected, nil},
		{"RequestPasskey", "-1", rejected, nil},
		{"RequestPasskey", "+1", rejected, nil},
		{"RequestPasskey", "1e3", rejected, nil},
		{"RequestPasskey", "١٢", rejected, nil},
	} {
		a, _ := newAgent()
		body := []any{device, uint32(1)}
		a.called(call(one.method, body[:len(signatures[one.method])]...))
		reply := a.answered("1 " + one.text)
		if verdict(reply) != one.want || (one.want == "yes" && !reflect.DeepEqual(reply.Body, one.body)) {
			t.Errorf("%s %q: %s", one.method, one.text, verdict(reply))
		}
	}
}

func TestOnlyTheLastQuestionIsAnswered(t *testing.T) {
	a, _ := newAgent()
	if a.answered("0 yes") != nil {
		t.Error("answered before any question")
	}
	a.called(call("RequestConfirmation", device, uint32(1)))
	for _, line := range []string{"", "yes", "0 yes", "2 yes", "01 yes", " 1 yes", "1\tyes"} {
		if reply := a.answered(line); reply != nil {
			t.Errorf("%q: %s", line, verdict(reply))
		}
	}
	a.called(call("DisplayPasskey", device, uint32(1), uint16(0)))
	if a.answered("1 yes") != nil {
		t.Error("an earlier question was answered")
	}
	a.called(call("RequestConfirmation", device, uint32(2)))
	if verdict(a.answered("3 yes")) != "yes" || a.answered("3 yes") != nil {
		t.Error("a question is answered once")
	}
}

func FuzzAnswered(f *testing.F) {
	f.Add("1 yes", uint8(0))
	f.Add("1 0000", uint8(1))
	f.Fuzz(func(t *testing.T, line string, which uint8) {
		method := []string{"RequestConfirmation", "RequestPinCode", "RequestPasskey"}[int(which)%3]
		a, _ := newAgent()
		body := []any{device, uint32(1)}
		a.called(call(method, body[:len(signatures[method])]...))
		reply := a.answered(line)
		if reply == nil || reply.Type == dbus.Error {
			return
		}
		ok := false
		switch method {
		case "RequestConfirmation":
			ok = line == "1 yes"
		case "RequestPinCode":
			pin := reply.Body[0].(string)
			ok = line == "1 "+pin && len(pin) >= 1 && len(pin) <= 16
		case "RequestPasskey":
			ok = reply.Body[0].(uint32) <= 999999
		}
		if !ok {
			t.Errorf("%s said yes to %q", method, line)
		}
	})
}
