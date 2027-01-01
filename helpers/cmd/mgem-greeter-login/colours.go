// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"encoding/json"
	"strconv"
	"time"

	"mgem/helpers/internal/dbus"
)

const (
	// coloursTime is how long it may take in all to reach AccountsService, to start it and to hear what colours
	// everyone has. The window is black until then, so that it does not come in one colour and turn into another.
	coloursTime = 3 * time.Second
	// coloursSize is how many numbers it keeps for an account, as session/org.mgem.LoginScreen.xml has it.
	coloursSize = 8
)

// coloured is the colours of someone who can be chosen, in numbers that the window knows the meaning of.
type coloured struct {
	ID      int      `json:"id"`
	Numbers []uint32 `json:"numbers"`
}

// colours returns the colours that people have handed over to AccountsService, as far as it tells them within patience.
// The error says why some may be missing.
func colours(people []account, patience time.Duration) ([]coloured, error) {
	found := []coloured{}
	if len(people) == 0 {
		return found, nil
	}
	bus, err := dbus.SystemUntil(time.Now().Add(patience))
	if err != nil {
		return found, err
	}
	defer bus.Close()
	service, err := bus.Owner("org.freedesktop.Accounts")
	if err != nil {
		return found, err
	}
	for at, one := range people {
		value, err := keptColours(bus, service, one.uid)
		if err != nil {
			return found, err
		}
		if numbers := checkedColours(value, one.uid); numbers != nil {
			found = append(found, coloured{at + 1, numbers})
		}
	}
	return found, nil
}

// keptColours returns what AccountsService, by its unique name, has for the account with this number, or nil where it
// refuses. The error is one of the connection, which is of no more use then.
func keptColours(bus *dbus.Conn, service string, uid uint32) (any, error) {
	number, err := dbus.Arguments("x", []any{json.Number(strconv.FormatUint(uint64(uid), 10))})
	if err != nil {
		return nil, err
	}
	object, err := bus.Request(&dbus.Message{Destination: service, Path: "/org/freedesktop/Accounts",
		Interface: "org.freedesktop.Accounts", Member: "FindUserById", Body: number})
	if object == nil {
		return nil, err
	}
	if err != nil || object.Signature != "o" {
		return nil, nil
	}
	kept, err := bus.Request(&dbus.Message{Destination: service, Path: object.Body[0].(dbus.ObjectPath),
		Interface: "org.freedesktop.DBus.Properties", Member: "Get", Body: []any{"org.mgem.LoginScreen", "Colours"}})
	if kept == nil {
		return nil, err
	}
	if err != nil || kept.Signature != "v" {
		return nil, nil
	}
	values, err := kept.Plain()
	if err != nil {
		return nil, nil
	}
	return values[0], nil
}

// checkedColours returns the colours in what was kept for the account with this number, or nil for anything else. Its
// number comes first: AccountsService goes by the login name, which someone else can have by now.
func checkedColours(value any, uid uint32) []uint32 {
	list, _ := value.([]any)
	if len(list) != coloursSize || list[0] != uid {
		return nil
	}
	var numbers []uint32
	for _, one := range list[1:] {
		number, ok := one.(uint32)
		if !ok || number > 0xffffff {
			return nil
		}
		numbers = append(numbers, number)
	}
	return numbers
}
