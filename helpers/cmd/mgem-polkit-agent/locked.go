// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"os"
	"path/filepath"
	"syscall"
)

// isLocked reports whether the lock screen hides the session, or is about to, or the black does so
// until then. While the lock screen holds its guard, only an empty file says that it was opened:
// without one it starts, perhaps again after a crash.
func isLocked() bool {
	folder := os.Getenv("XDG_RUNTIME_DIR")
	session := os.Getenv("HYPRLAND_INSTANCE_SIGNATURE")
	if session == "" {
		session = "none"
	}
	// Idle.qml writes the session there that is black.
	if hiding, err := os.ReadFile(filepath.Join(folder, "mgem-hiding")); err == nil && string(hiding) == session {
		return true
	}
	guard, err := os.OpenFile(filepath.Join(folder, "mgem-lock.guard"), os.O_WRONLY|os.O_CREATE|os.O_TRUNC, 0o666)
	if err != nil {
		return false
	}
	defer guard.Close()
	if syscall.Flock(int(guard.Fd()), syscall.LOCK_SH|syscall.LOCK_NB) != syscall.EWOULDBLOCK {
		return false
	}
	opened, err := os.Stat(filepath.Join(folder, "mgem-locked"))
	return err != nil || opened.Size() > 0
}
