// SPDX-License-Identifier: GPL-3.0-or-later

// How Hyprland's own part of the desktop portal is made to share something.

package main

import (
	"context"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"strconv"
	"syscall"

	"mgem/helpers/internal/dbus"
	"mgem/helpers/internal/portal"
)

const hyprlandsName = "org.freedesktop.impl.portal.desktop.mgem"

// hyprlandsFile is the program itself, in the package mgem-hyprland. A test has its own.
var hyprlandsFile = "/usr/lib64/mgem/hyprland/libexec/xdg-desktop-portal-hyprland"

// asker is what is needed of a portal.Part to ask others, and the portal itself.
type asker interface {
	Ask(ctx context.Context, m *dbus.Message) (*dbus.Message, error)
	AskBus(ctx context.Context, member string, arguments ...any) (*dbus.Message, error)
	Owner(ctx context.Context, name string) (string, error)
	Settled(ctx context.Context) error
}

// open has Hyprland's portal share what it is given by way of TakeChoice, in a session of its own with the same path,
// and returns what it says of the stream. The session is there from the first call on, also after an error.
func open(ctx context.Context, bus asker, owner string, s *session, start *dbus.Message) (any, error) {
	ask := func(member string, arguments ...any) ([]any, error) {
		reply, err := bus.Ask(ctx, &dbus.Message{Destination: owner, Path: portal.Path, Interface: interfaceName,
			Member: member, Body: arguments})
		if err != nil {
			return nil, err
		}
		body, err := reply.Plain()
		if err != nil {
			return nil, err
		}
		if len(body) != 2 || body[0] != uint32(0) {
			return nil, fmt.Errorf("%s of Hyprland's portal has come to nothing", member)
		}
		return body, nil
	}
	handle, parent := start.Body[0], start.Body[3]
	if _, err := ask("CreateSession", handle, s.path, s.id, dbus.Dict{}); err != nil {
		return nil, err
	}
	if _, err := ask("SelectSources", handle, s.path, s.id, dbus.Dict{"cursor_mode": s.wants.cursor}); err != nil {
		return nil, err
	}
	body, err := ask("Start", handle, s.path, s.id, parent, dbus.Dict{})
	if err != nil {
		return nil, err
	}
	results, _ := body[1].(map[string]any)
	return streamsOf(results["streams"])
}

// streamsOf returns the one stream in the answer of Hyprland's portal, as it is handed on.
func streamsOf(value any) (any, error) {
	errOther := errors.New("Hyprland's portal has given no stream")
	all, _ := value.([]any)
	if len(all) != 1 {
		return nil, errOther
	}
	one, _ := all[0].([]any)
	if len(one) != 2 {
		return nil, errOther
	}
	node, isNode := one[0].(uint32)
	told, _ := one[1].(map[string]any)
	if !isNode {
		return nil, errOther
	}
	facts := map[string]any{}
	for name, kind := range map[string]string{"position": "(ii)", "size": "(ii)", "source_type": "u", "mapping_id": "s",
		"pipewire-serial": "t"} {
		if value, given := told[name]; given {
			value, err := numbers(value)
			if err != nil {
				return nil, err
			}
			facts[name] = []any{kind, value}
		}
	}
	body, err := dbus.Arguments("a(ua{sv})", []any{[]any{[]any{portal.Number(node), facts}}})
	if err != nil {
		return nil, err
	}
	return body[0], nil
}

// numbers returns a value as dbus.Arguments takes it.
func numbers(value any) (any, error) {
	switch value := value.(type) {
	case string:
		return value, nil
	case int32:
		return portal.Number(value), nil
	case uint32:
		return portal.Number(value), nil
	case uint64:
		return portal.Number(value), nil
	case []any:
		var all []any
		for _, one := range value {
			one, err := numbers(one)
			if err != nil {
				return nil, err
			}
			all = append(all, one)
		}
		return all, nil
	}
	return nil, fmt.Errorf("Hyprland's portal says %T of a stream", value)
}

// closeSession has Hyprland's portal end a session. Its stream is gone soon after the answer.
func closeSession(ctx context.Context, bus asker, owner string, path dbus.ObjectPath) error {
	_, err := bus.Ask(ctx, &dbus.Message{Destination: owner, Path: path, Interface: portal.SessionInterface,
		Member: "Close"})
	return err
}

// stopHyprlands ends Hyprland's portal, and with it all that is shared. Only the person's own of MGEM's package is
// meant. Another Hyprland on the computer has its portal in another place.
func stopHyprlands() {
	all, _ := filepath.Glob("/proc/[0-9]*/exe")
	for _, link := range all {
		// Those of other people cannot be read.
		if file, err := os.Readlink(link); err != nil || file != hyprlandsFile && file != hyprlandsFile+" (deleted)" {
			continue
		}
		if pid, err := strconv.Atoi(filepath.Base(filepath.Dir(link))); err == nil {
			syscall.Kill(pid, syscall.SIGKILL)
		}
	}
}
