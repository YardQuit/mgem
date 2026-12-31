// SPDX-License-Identifier: GPL-3.0-or-later

// Package typed reads what a person types, a password as a rule, so that no copy of it is left in the memory of
// the program.
package typed

import (
	"fmt"
	"os"
	"syscall"
)

// NewRoom returns memory for what is typed. Go neither moves nor copies it, and it is not written
// to swap where the system lets a program ask for that.
func NewRoom(size int) ([]byte, error) {
	room, err := syscall.Mmap(-1, 0, size, syscall.PROT_READ|syscall.PROT_WRITE, syscall.MAP_ANON|syscall.MAP_PRIVATE)
	if err != nil {
		return nil, fmt.Errorf("memory for what is typed: %w", err)
	}
	if err := syscall.Mlock(room); err != nil {
		// Without it a password can still be given.
		fmt.Fprintln(os.Stderr, "What is typed could be written to swap:", err)
	}
	return room, nil
}

// Find returns where a byte is in text, or -1. It and Move do byte by byte what Go's own functions
// do with 16 or more at a time. So many stay in a register of the processor, and Go's memory gets
// a copy of the registers whenever a signal comes, as Go sends itself, which nothing wipes.
func Find(text []byte, wanted byte) int {
	for at, b := range text {
		if b == wanted {
			return at
		}
	}
	return -1
}

// Move copies from to the start of to, which may be the same memory further to the front.
func Move(to, from []byte) {
	for at, b := range from {
		to[at] = b
	}
}

// CloseMemory keeps what is typed out of what a crash leaves on the disk, and keeps the person's
// other programs from reading it here, with a debugger or in /proc.
func CloseMemory() error {
	if err := syscall.Setrlimit(syscall.RLIMIT_CORE, &syscall.Rlimit{}); err != nil {
		return fmt.Errorf("a limit for crashes: %w", err)
	}
	if _, _, failure := syscall.RawSyscall(syscall.SYS_PRCTL, syscall.PR_SET_DUMPABLE, 0, 0); failure != 0 {
		return fmt.Errorf("closing the memory: %w", failure)
	}
	return nil
}
