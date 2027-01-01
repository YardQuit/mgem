// SPDX-License-Identifier: GPL-3.0-or-later

// Package relay has the lines by which "mgem-prompt receive" on another computer speaks with "mgem-prompt send" here,
// and that one with mgem-put-key when a window has asked for it. Each has a mark, a word and a text.
package relay

import "strings"

// Mark is before each line, as anything else that is set up for a login can write too.
const Mark = "MGEM-PROMPT "

// The words after the mark.
const (
	// Written by the shell there before the program runs.
	System  = "system"  // what the computer is: "Linux x86_64"
	Closed  = "closed"  // nothing can be written in the home folder
	Send    = "send"    // the program is waited for
	Damaged = "damaged" // it did not arrive as it was sent
	Stuck   = "stuck"   // it cannot be run

	// Written by the program.
	Ready  = "ready"  // it runs and waits for its order
	Say    = "say"    // a sentence
	Item   = "item"   // one thing of a list, or a line of a file
	Ask    = "ask"    // it waits for Yes, and takes anything else for a no
	Done   = "done"   // all is done
	Failed = "failed" // it is not, and why was said

	// Written here alone, for mgem-put-key.
	Reached   = "reached"   // the login is done and the computer answers
	Unreached = "unreached" // ssh ended before that
	Broken    = "broken"    // the text is why it ended, in words of this computer
)

// Yes is the answer that agrees to what was told before Ask.
const Yes = "yes"

// Line returns a line without its end. A text of several lines becomes one.
func Line(word, text string) string {
	return strings.TrimRight(Mark+word+" "+strings.ReplaceAll(text, "\n", " "), " ")
}

// Parse returns the word and the text of a line, and whether it has the mark.
func Parse(line string) (word, text string, marked bool) {
	rest, marked := strings.CutPrefix(line, Mark)
	if !marked {
		return "", "", false
	}
	word, text, _ = strings.Cut(rest, " ")
	return word, text, true
}
