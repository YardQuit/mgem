// SPDX-License-Identifier: GPL-3.0-or-later

// Command mgem-password changes the password of whoever runs it, for the window with the accounts. It has the system's
// passwd do so, which asks for the present password first and says whether the new one is good enough.
//
// Whenever something changes it prints a line with a JSON object:
//
//	asks     what is to be typed now: "present", "new" or "again", or empty while passwd is at work
//	trouble  why the last answer led to nothing: "present" when that is not the password, "refused" when the new one is
//	         not taken, "differ" when the two were not the same, "early" when the last change is too new, "unable" when
//	         passwd cannot change it at all, or empty
//	reason   why a new one was refused, as in words.go
//	least    how many letters a new one must have, where the reason is that and passwd says so
//	detail   what passwd said, where there is no word of ours for it
//	changed  whether the password is changed. Then the program ends, as it does after "early" and "unable"
//
// Each line of its input is an object with an "answer" to what is asked. The present password is kept until the end, so
// that it need not be typed again after a new one that is refused. When the input ends, passwd is ended with nothing
// changed. Only when it has the new password twice is it left to finish.
//
// What is typed is only ever in the rooms of internal/typed, from the input to passwd.
package main

import (
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"os"
	"os/signal"
	"sync"
	"syscall"

	"mgem/helpers/internal/typed"
)

const (
	// maxLine is how long a line of the input may be. A letter takes up to six bytes in JSON.
	maxLine = 4 << 10
	// maxAnswer is how many bytes an answer may have. PAM cuts what is longer than 511.
	maxAnswer = 500
)

func main() {
	if len(os.Args) != 1 {
		fmt.Fprintln(os.Stderr, "usage: mgem-password")
		os.Exit(2)
	}
	if err := run(os.Stdin, os.Stdout, "/usr/bin/passwd"); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}

func run(in io.Reader, out io.Writer, passwd string) error {
	// A window that has crashed takes nothing any longer, and passwd still has to be seen to its end.
	signal.Ignore(syscall.SIGPIPE)
	if err := typed.CloseMemory(); err != nil {
		return err
	}
	var rooms [3][]byte
	for at, size := range []int{maxLine, maxAnswer + 1, maxAnswer + 1} {
		room, err := typed.NewRoom(size)
		if err != nil {
			return err
		}
		defer clear(room)
		rooms[at] = room
	}
	c := change{passwd: passwd, answer: rooms[1], present: rooms[2], typed: make(chan int, 1), gone: make(chan struct{}),
		out: json.NewEncoder(out)}
	go func() {
		typed.Listen(in, rooms[0], c.told)
		close(c.gone)
	}()
	c.toTheEnd()
	return nil
}

// change is one password on its way.
type change struct {
	passwd string
	// answer is the room for what was typed last, and present the one for the present password, of so many bytes. It is
	// not known yet at 0, as one without a password is not asked for it.
	answer, present []byte
	known           int
	// typed gets the length of each answer that was asked for, and gone is closed with the window.
	typed chan int
	gone  chan struct{}
	out   *json.Encoder

	// turn is held by whoever looks at asked, which is whether an answer is wanted.
	turn  sync.Mutex
	asked bool
}

// untypable is what is told of an answer that passwd would not take whole, by what was asked.
var untypable = map[string]state{
	"present": {Trouble: "present"}, "again": {Trouble: "differ"}, "new": {Trouble: "refused", refusal: refusal{Reason: "signs"}},
}

// state is what the window is told.
type state struct {
	Asks    string `json:"asks"`
	Trouble string `json:"trouble"`
	refusal
	Changed bool `json:"changed"`
}

// told takes a line of the window, which is wiped when this returns. An answer that nobody waits for is left alone.
func (c *change) told(line []byte) {
	said, ok := typed.Fields(line)
	answer, given := said["answer"].([]byte)
	c.turn.Lock()
	defer c.turn.Unlock()
	if !ok || !given || !c.asked {
		return
	}
	c.asked = false
	if len(answer) > maxAnswer || !oneLine(answer) {
		c.typed <- -1
		return
	}
	typed.Move(c.answer, answer)
	c.typed <- len(answer)
}

// oneLine reports whether passwd would take all of an answer as one.
func oneLine(answer []byte) bool {
	for _, b := range answer {
		if b < ' ' || b == 0x7f {
			return false
		}
	}
	return true
}

// ask has the window ask for something, and returns how many bytes of the answer are in its room, or false when the
// window is gone.
func (c *change) ask(now state) (int, bool) {
	c.turn.Lock()
	c.asked = true
	c.turn.Unlock()
	c.out.Encode(now)
	var length int
	select {
	case length = <-c.typed:
	case <-c.gone:
		// An answer that came before the window went still counts.
		select {
		case length = <-c.typed:
		default:
			return 0, false
		}
	}
	c.out.Encode(state{})
	return length, true
}

// toTheEnd runs passwd, and again after each answer that it did not take, until the password is changed or cannot be.
func (c *change) toTheEnd() {
	defer clear(c.present)
	defer clear(c.answer)
	var trouble state
	for {
		end, gone := c.once(trouble)
		if gone {
			return
		}
		if end.Changed || end.Trouble == "early" || end.Trouble == "unable" {
			c.out.Encode(end)
			return
		}
		if end.Trouble == "present" {
			clear(c.present)
			c.known = 0
		}
		trouble = end
	}
}

// once runs passwd one time, with the trouble that the last time had, and returns what came of it, or that the window
// is gone and nothing was changed.
func (c *change) once(trouble state) (end state, gone bool) {
	passwd, err := start(c.passwd)
	if err != nil {
		fmt.Fprintln(os.Stderr, err)
		return state{Trouble: "unable"}, false
	}
	defer passwd.end()
	// What passwd has said since the last answer, and what that was an answer to.
	said, last := "", ""
	for {
		question := kindOf(said)
		if question == "" || question == "unknown" {
			more, err := passwd.listen(c.gone, question, last == "again")
			said += more
			switch {
			case err == nil:
				continue
			case errors.Is(err, errGone):
				return state{}, true
			case !errors.Is(err, io.EOF):
				fmt.Fprintln(os.Stderr, err)
				return state{Trouble: "unable"}, false
			case passwd.program.Wait() == nil:
				return state{Changed: true}, false
			}
			return verdict(last, said), false
		}
		// It asks once more, as some do after a wrong one.
		if question == "present" && last == "present" {
			return state{Trouble: "present"}, false
		}
		if question == "new" && (last == "new" || last == "again") {
			trouble = verdict(last, said)
		}
		said, last = "", question
		if question == "present" && c.known > 0 {
			passwd.send(c.present, c.known)
			continue
		}
		now := state{Asks: question}
		if question != "again" {
			now.Trouble, now.refusal = trouble.Trouble, trouble.refusal
			trouble = state{}
		}
		length, there := c.ask(now)
		if !there {
			return state{}, true
		}
		if length < 0 {
			return untypable[question], false
		}
		if question == "present" {
			typed.Move(c.present, c.answer[:length])
			c.known = length
		}
		passwd.send(c.answer, length)
		clear(c.answer)
	}
}
