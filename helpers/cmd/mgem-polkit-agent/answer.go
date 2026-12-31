// SPDX-License-Identifier: GPL-3.0-or-later

package main

import "mgem/helpers/internal/typed"

// maxAnswer is how many bytes of an answer polkit's helper takes. It reads 511 with the end of the
// line, and would take the rest for the answer to its next question.
const maxAnswer = 510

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
	typed.Move(a.room, text)
	a.size = len(text) + 1
	a.room[len(text)] = '\n'
	return true
}

func (a *answer) line() []byte { return a.room[:a.size] }

func (a *answer) wipe() {
	clear(a.room)
	a.size = 0
}
