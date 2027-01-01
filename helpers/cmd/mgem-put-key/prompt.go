// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"context"
	"errors"
	"fmt"
	"io"
	"os"
	"slices"
	"strings"
	"sync/atomic"

	"mgem/helpers/internal/lines"
	"mgem/helpers/internal/relay"
	"mgem/helpers/internal/shown"
)

// A test puts another in its place.
var promptProgram = "/usr/libexec/mgem-prompt"

// mostTold is how many lines mgem-prompt can have waiting here. It lets no more than 200 through from a computer.
const mostTold = 256

// carrying is one run of "mgem-prompt carry", which does the work with the prompt and keeps to one ssh for it.
type carrying struct {
	answers *os.File
	told    chan string
	ended   chan ending
	stop    context.CancelFunc
	// reached is whether the other computer has answered it, and agreed whether it was told yes.
	reached atomic.Bool
	agreed  bool
}

// speak starts mgem-prompt with the words for ssh that say how to log in.
func (e *errand) speak(stopping context.Context, more, login []string) (*carrying, error) {
	if _, err := os.Stat(promptProgram); err != nil {
		return nil, errors.New("The package mgem-prompt is missing here")
	}
	in, answers, err := os.Pipe()
	if err != nil {
		return nil, err
	}
	defer in.Close()
	said, out := io.Pipe()
	t := &carrying{answers: answers, told: make(chan string, mostTold), ended: make(chan ending, 1)}
	stopping, t.stop = context.WithCancel(stopping)
	words := slices.Concat([]string{"carry", e.Prompt, e.Name, "-v", "-E", e.logPath(), "-o", strict}, login,
		careful, e.target())
	// Started here and not below, as the first thread is the one that lasts.
	finish := e.start(stopping, in, out, t.reached.Load, more, promptProgram, words...)
	go lines.Read(said, mostLine, t.told)
	go func() {
		how := finish()
		out.Close()
		t.ended <- how
	}()
	return t, nil
}

// agree says yes to what was told. Where nobody takes it any more, that shows in what is heard next.
func (t *carrying) agree() {
	t.agreed = true
	t.answers.WriteString(relay.Yes + "\n")
}

// hear returns the next word that decides something, or an empty one when there is none any more, and the lines for the
// person that came before it, or the reason that is given with it.
func (t *carrying) hear(progress func(string)) (word, text string) {
	var said []string
	for line := range t.told {
		word, text, _ := relay.Parse(line)
		switch word {
		case relay.Say, relay.Item:
			said = append(said, text)
		case relay.Reached:
			t.reached.Store(true)
			progress("reached")
		case relay.Broken:
			return word, text
		case relay.Ask, relay.Done, relay.Failed, relay.Unreached:
			return word, strings.Join(said, "\n")
		}
	}
	return "", ""
}

// finish waits until the run is over, and returns how it ended.
func (t *carrying) finish() ending {
	t.answers.Close()
	how := <-t.ended
	t.stop()
	return how
}

// hangUp ends a run that still waits for an answer.
func (e *errand) hangUp() {
	if e.carrying != nil {
		e.carrying.stop()
		e.carrying.finish()
		e.carrying = nil
	}
}

// carry has the prompt put there or taken away. It logs in as the person's ssh does, by a key first and then by the
// password of the account, each with a run of its own, so that it is known which of the two is asked for.
func (e *errand) carry(stopping context.Context) state {
	if e.carrying != nil {
		// The person has said yes.
		told, _ := e.listen()
		return told
	}
	for {
		// ssh itself asks again when a password did not open a key, and goes on to the next key after the third time.
		// That a key was opened and the other computer did not take it is thus no wrong password.
		more := []string{"MGEM_ANY_KEY=1", "MGEM_COMPUTER=" + e.Name, "MGEM_LOG=" + e.logPath()}
		login := []string{"-o", fmt.Sprint("NumberOfPasswordPrompts=", keyTries), "-o", "AddKeysToAgent=no",
			"-o", "PreferredAuthentications=gssapi-with-mic,hostbased,publickey"}
		if e.absent {
			more, login = e.byPassword()
		}
		os.Remove(e.logPath())
		t, err := e.speak(stopping, more, login)
		if err != nil {
			return state{State: "halted", Text: err.Error()}
		}
		e.carrying = t
		told, ended := e.listen()
		if told.State != "" {
			return told
		}
		log, _ := os.ReadFile(e.logPath())
		found := read(string(log), "")
		word, text, _ := strings.Cut(ended.asked, " ")
		switch {
		case stopping.Err() != nil:
			return state{}
		case found.unverified:
			return e.judge(stopping, found)
		case word == "cancelled", word == "prompt":
			return state{State: word}
		case word == "odd":
			return state{State: "odd", Text: shown.Text(text, mostLetters, mostLines)}
		case found.heldOff:
			return state{State: "heldoff"}
		case ended.slow:
			return state{State: "unreached"}
		case found.entered:
			return state{State: "halted", Text: e.Name + " has ended the connection right after the login. " +
				"Nothing is changed"}
		case found.methods == nil:
			return stuck(found)
		case e.absent && word == "":
			return state{State: "failed", Text: shown.Text(found.reason, mostLetters, mostLines)}
		case e.absent:
			return state{State: "password"}
		case found.takesPasswords():
			e.absent = true
		case found.partly:
			return state{State: "refused"}
		default:
			return state{State: "keysonly"}
		}
	}
}

// listen follows the run to where the person is asked or to its end. Without a login the state is empty, and the log
// of ssh says why.
func (e *errand) listen() (state, ending) {
	t := e.carrying
	word, text := t.hear(e.progress)
	if word == relay.Ask {
		return state{State: "asked", Text: text}, ending{}
	}
	ended := t.finish()
	e.carrying = nil
	switch {
	case word == relay.Done && t.agreed, word == relay.Done && e.Prompt == "remove":
		return state{State: "done", Text: text}, ended
	case word == relay.Done:
		return state{State: "there", Text: text}, ended
	case word == relay.Failed:
		return state{State: "failed", Text: text}, ended
	case !t.reached.Load() && (word != relay.Broken || ended.code == -1):
		// One that was stopped from here gives that as its reason.
		return state{}, ended
	case word == "":
		text = "mgem-prompt has ended. How far it got is not known"
	}
	return state{State: "halted", Text: text}, ended
}
