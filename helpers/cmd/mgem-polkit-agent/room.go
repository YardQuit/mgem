// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"fmt"
	"os"
	"syscall"
)

// maxAnswer is how many bytes of an answer polkit's helper takes. It reads 511 with the end of the
// line, and would take the rest for the answer to its next question.
const maxAnswer = 510

// newRoom returns memory for what is typed. Go neither moves nor copies it, and it is not written
// to swap where the system lets a program ask for that.
func newRoom(size int) ([]byte, error) {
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

// find returns where a byte is in text, or -1. It and move do byte by byte what Go's own functions
// do with 16 or more at a time. So many stay in a register of the processor, and Go's memory gets
// a copy of the registers whenever a signal comes, as Go sends itself, which nothing wipes.
func find(text []byte, wanted byte) int {
	for at, b := range text {
		if b == wanted {
			return at
		}
	}
	return -1
}

// move copies from to the start of to, which may be the same memory further to the front.
func move(to, from []byte) {
	for at, b := range from {
		to[at] = b
	}
}

// answer is one that was typed and is on its way to a check, with the end of its line.
type answer struct {
	room []byte
	size int
}

// put takes a copy of text, and reports false for one that is too long.
func (a *answer) put(text []byte) bool {
	a.wipe()
	if len(text) > maxAnswer {
		return false
	}
	move(a.room, text)
	a.size = len(text) + 1
	a.room[len(text)] = '\n'
	return true
}

func (a *answer) line() []byte { return a.room[:a.size] }

func (a *answer) wipe() {
	clear(a.room)
	a.size = 0
}
