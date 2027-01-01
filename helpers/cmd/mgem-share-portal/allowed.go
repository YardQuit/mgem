// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"errors"
	"os"
	"path/filepath"
	"syscall"
	"time"

	"mgem/helpers/internal/portal"
)

// What keeps anything from being shared now.
var (
	errLocked   = errors.New("the screen is locked")
	errPassword = errors.New("a password is asked for, or the screens go off")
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
	return nil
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
