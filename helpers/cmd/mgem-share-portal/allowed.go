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
	errAway     = errors.New("another session is in front")
	errSilent   = errors.New("logind does not say which session is in front")
)

func guardFile() string { return filepath.Join(os.Getenv("XDG_RUNTIME_DIR"), "mgem-lock.guard") }

// mayBegin returns why nothing may be shared now, or nil. mgem-lock holds its guard from before it ends what is shared
// until the screen is open again, so that nothing begins in between.
func mayBegin() error {
	if isHeld() {
		return errLocked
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
	return inFront()
}

// inFront returns nil when MGEM's own session has the screen and the keyboard, and otherwise errAway, or errSilent where
// that cannot be known. Without logind, or outside of a session that it knows, nobody can take them.
func inFront() error {
	const logind = "org.freedesktop.login1"
	// The one that logind calls "auto" can be another desktop of the same person. Hyprland runs in its own.
	hyprland, err := portal.HyprlandPID()
	if err != nil {
		return err
	}
	bus, err := dbus.SystemUntil(time.Now().Add(time.Second))
	if errors.Is(err, os.ErrNotExist) || errors.Is(err, syscall.ECONNREFUSED) {
		return nil
	}
	if err != nil {
		return errSilent
	}
	defer bus.Close()
	var refusal *dbus.Refusal
	owner, err := bus.Owner(logind)
	if errors.As(err, &refusal) {
		return nil
	}
	if err != nil {
		return errSilent
	}
	reply, err := bus.Request(&dbus.Message{Destination: owner, Path: "/org/freedesktop/login1",
		Interface: logind + ".Manager", Member: "GetSessionByPID", Body: []any{uint32(hyprland)}})
	if errors.As(err, &refusal) && refusal.Name == logind+".NoSessionForPID" {
		return nil
	}
	if err != nil || reply.Signature != "o" {
		return errSilent
	}
	reply, err = bus.Request(&dbus.Message{Destination: owner, Path: reply.Body[0].(dbus.ObjectPath),
		Interface: "org.freedesktop.DBus.Properties", Member: "Get", Body: []any{logind + ".Session", "Active"}})
	if err != nil {
		return errSilent
	}
	values, err := reply.Plain()
	if err != nil || len(values) != 1 {
		return errSilent
	}
	switch values[0] {
	case true:
		return nil
	case false:
		return errAway
	}
	return errSilent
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
