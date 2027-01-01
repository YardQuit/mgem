// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"errors"
	"os"
	"path/filepath"
	"syscall"
	"time"

	"mgem/helpers/internal/dbus"
	"mgem/helpers/internal/portal"
)

// What keeps anything from being shared now.
var (
	errLocked   = errors.New("the screen is locked")
	errPassword = errors.New("a password is asked for, or the screens go off")
	errAway     = errors.New("another person has the computer, or logind does not say")
)

func guardFile() string { return filepath.Join(os.Getenv("XDG_RUNTIME_DIR"), "mgem-lock.guard") }

// mayBegin returns why nothing may be shared now, or nil. mgem-lock holds its guard from before it ends what is shared
// until the screen is open again, so that nothing begins in between.
func mayBegin() error {
	if isHeld() {
		return errLocked
	}
	if isAway() {
		return errAway
	}
	var session struct{ Locked *bool }
	if err := portal.AskHyprland(&session, "-j", "locked"); err != nil {
		return err
	}
	if session.Locked == nil || *session.Locked {
		return errLocked
	}
	// As hyprland/pictures.lua tells it, and as no picture is taken then either.
	var seen struct{ Closed *string }
	if err := portal.AskHyprland(&seen, "repl", "return mgem.pictures.seen()"); err != nil {
		return err
	}
	if seen.Closed == nil || *seen.Closed != "" {
		return errPassword
	}
	return nil
}

// isAway reports whether another session has the screen and the keyboard. Without logind nobody can take them so.
func isAway() bool {
	const logind = "org.freedesktop.login1"
	bus, err := dbus.SystemUntil(time.Now().Add(time.Second))
	if err != nil {
		return !errors.Is(err, os.ErrNotExist) && !errors.Is(err, syscall.ECONNREFUSED)
	}
	defer bus.Close()
	var refusal *dbus.Refusal
	owner, err := bus.Owner(logind)
	if err != nil {
		return !errors.As(err, &refusal)
	}
	// "auto" is the session on the screen also for what systemd has started beside it. Without a session there is
	// nobody to take it from.
	reply, err := bus.Request(&dbus.Message{Destination: owner, Path: "/org/freedesktop/login1/session/auto",
		Interface: "org.freedesktop.DBus.Properties", Member: "Get", Body: []any{logind + ".Session", "Active"}})
	if err != nil {
		return !errors.As(err, &refusal) || refusal.Name != "org.freedesktop.DBus.Error.UnknownObject"
	}
	values, err := reply.Plain()
	return err != nil || len(values) != 1 || values[0] != true
}

// isHeld reports whether mgem-lock has its guard. "mgem-lock wait" takes it for a moment only to look, so it is tried
// more than once.
func isHeld() bool {
	file, err := os.Open(guardFile())
	if errors.Is(err, os.ErrNotExist) {
		return false
	}
	if err != nil {
		return true
	}
	defer file.Close()
	for range 4 {
		if syscall.Flock(int(file.Fd()), syscall.LOCK_SH|syscall.LOCK_NB) == nil {
			return false
		}
		time.Sleep(30 * time.Millisecond)
	}
	return true
}

// unlocked waits until mgem-lock has given up its guard.
func unlocked() {
	file, err := os.Open(guardFile())
	if err != nil {
		return
	}
	defer file.Close()
	for syscall.Flock(int(file.Fd()), syscall.LOCK_SH) == syscall.EINTR {
	}
}
