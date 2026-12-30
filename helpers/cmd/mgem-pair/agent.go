// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"encoding/json"
	"fmt"
	"io"
	"strconv"
	"strings"
	"unicode"
	"unicode/utf8"

	"mgem/helpers/internal/dbus"
)

const (
	agentPath      = dbus.ObjectPath("/org/mgem/pairing")
	agentInterface = "org.bluez.Agent1"
)

// signatures has the methods of an agent and the arguments that each takes.
var signatures = map[string]string{
	"Release": "", "Cancel": "",
	"RequestPinCode": "o", "DisplayPinCode": "os",
	"RequestPasskey": "o", "DisplayPasskey": "ouq",
	"RequestConfirmation": "ou", "RequestAuthorization": "o", "AuthorizeService": "os",
}

// kinds says how the window is told of each method that waits for an answer.
var kinds = map[string]string{"RequestPinCode": "pin", "RequestPasskey": "passkey", "RequestConfirmation": "confirm"}

// agent is what BlueZ asks while one device is paired. It passes questions on to the window
// and the window's answers back. It only decides; what it returns is for the caller to send.
type agent struct {
	device dbus.ObjectPath
	// bluez is the name on the bus of the one that the agent was registered with.
	bluez string
	out   io.Writer
	// number is that of the last line said, the only one that can be answered.
	number int
	// waiting is the call that the window's answer is for, or nil.
	waiting *dbus.Message
}

// say writes one line for the window.
func (a *agent) say(kind, code string) {
	a.number++
	// A string always has a form in JSON.
	quoted, _ := json.Marshal(code)
	fmt.Fprintf(a.out, "{\"id\": %d, \"kind\": \"%s\", \"code\": %s}\n", a.number, kind, quoted)
}

func refuse(call *dbus.Message) *dbus.Message {
	return call.Refuse("org.bluez.Error.Rejected", "Refused")
}

// drop gives up the question that waits, if one does, and returns its refusal.
func (a *agent) drop() *dbus.Message {
	if a.waiting == nil {
		return nil
	}
	call := a.waiting
	a.waiting = nil
	return refuse(call)
}

// called takes a method call that arrived and returns what to send back now. Among it may be
// nil, which is nothing to send.
func (a *agent) called(call *dbus.Message) []*dbus.Message {
	signature, known := signatures[call.Member]
	now := func(reply *dbus.Message) []*dbus.Message { return []*dbus.Message{reply} }
	switch {
	case call.Path != agentPath || call.Interface != agentInterface || !known:
		return now(call.Refuse("org.freedesktop.DBus.Error.UnknownMethod", "Unknown method"))
	case call.Sender != a.bluez:
		return now(refuse(call))
	case call.Signature != signature:
		return now(call.Refuse("org.freedesktop.DBus.Error.InvalidArgs", "Wrong arguments"))
	case call.Member == "Release" || call.Member == "Cancel":
		a.waiting = nil
		a.say("none", "")
		return now(call.Reply())
	// The last two come only when the other side begins.
	case call.Body[0] != a.device || call.Member == "RequestAuthorization" || call.Member == "AuthorizeService":
		return now(refuse(call))
	}
	// Only the last line said can be answered, so an earlier question never will be.
	old := a.drop()
	switch call.Member {
	case "DisplayPinCode":
		a.say("show", call.Body[1].(string))
		return []*dbus.Message{old, call.Reply()}
	case "DisplayPasskey":
		a.say("show", passkey(call.Body[1].(uint32)))
		return []*dbus.Message{old, call.Reply()}
	}
	a.waiting = call
	code := ""
	if call.Member == "RequestConfirmation" {
		code = passkey(call.Body[1].(uint32))
	}
	a.say(kinds[call.Member], code)
	return now(old)
}

func passkey(number uint32) string { return fmt.Sprintf("%06d", number) }

// answered takes a line from the window, "ID TEXT", and returns what to send to BlueZ, or
// nil when the line answers nothing that is waiting.
func (a *agent) answered(line string) *dbus.Message {
	id, text, _ := strings.Cut(line, " ")
	call := a.waiting
	if call == nil || id != strconv.Itoa(a.number) {
		return nil
	}
	a.waiting = nil
	switch kinds[call.Member] {
	case "confirm":
		if text == "yes" {
			return call.Reply()
		}
	case "pin":
		if isPIN(text) {
			return call.Reply(text)
		}
	case "passkey":
		if number, err := strconv.ParseUint(text, 10, 32); err == nil && len(text) <= 6 {
			return call.Reply(uint32(number))
		}
	}
	return refuse(call)
}

// isPIN reports whether BlueZ can take text as a PIN: 1 to 16 bytes that can be typed.
func isPIN(text string) bool {
	return len(text) >= 1 && len(text) <= 16 && utf8.ValidString(text) &&
		strings.IndexFunc(text, func(r rune) bool { return !unicode.IsPrint(r) }) < 0
}
