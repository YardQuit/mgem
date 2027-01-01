// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"bytes"
	"context"
	"os"
	"path/filepath"
	"slices"
	"strings"

	"mgem/helpers/internal/shown"
)

// How much is shown of what another computer or ssh says.
const mostLetters, mostLines = 300, 3

// Why a fingerprint cannot be judged or kept: the settings name no file for it or it is not plain which, they know the
// computer by who signs its key, or they leave it to a program.
const (
	nowhere = "The file that the fingerprints of computers are kept in is a link to a folder that is not there."
	unplain = "The settings of SSH do not say plainly which file the fingerprints of computers are kept in."
	signed  = "The settings of SSH know this computer by a certificate, and it does not show one that holds."
	asking  = "The settings of SSH have a program that knows the fingerprints (KnownHostsCommand), and not this one."
)

// How often the password of the key is asked for.
const keyTries = 3

// state is what is told after each step. main.go lists the states.
type state struct {
	State   string        `json:"state"`
	Turn    int           `json:"turn"`
	Account string        `json:"account"`
	Address string        `json:"address"`
	Port    string        `json:"port"`
	Shown   *fingerprint  `json:"shown,omitempty"`
	Kept    []fingerprint `json:"kept,omitempty"`
	Forgets bool          `json:"forgets,omitempty"`
	Text    string        `json:"text,omitempty"`
}

// errand is one key, or the prompt, on its way to one computer.
type errand struct {
	job
	askpass string
	// folder is in memory and goes with the program.
	folder string
	// to is where the settings of SSH lead, once they were asked.
	to *place
	// absent is whether the computer has just said that it does not have the key, and sent whether it was put there.
	// They save connections: a computer holds off who fails a few times. For the prompt, absent is whether none of the
	// person's keys logs in there, so that the password is asked for.
	absent, sent bool
	// met has the lines for the file with the known computers, of one that was not met before.
	met []byte
	// offending are the files with a fingerprint that does not hold any more.
	offending []string
	// carrying is the run of mgem-prompt that has asked for a yes.
	carrying *carrying
	// progress tells of something that is not waited with.
	progress func(word string)
	// trouble is why something that the person agreed to could not be done, until it is told.
	trouble string
}

// next goes on as far as it can without the person, and returns the state it has come to.
func (e *errand) next(stopping context.Context) state {
	told := e.advance(stopping)
	if e.to != nil {
		told.Account, told.Address, told.Port = e.to.account, e.to.address, e.to.port
	}
	return told
}

func (e *errand) advance(stopping context.Context) state {
	if e.to == nil {
		to, said := e.resolve(stopping)
		if to == nil {
			return state{State: "settings", Text: shown.Text(said, mostLetters, mostLines)}
		}
		e.to = to
	}
	if e.trouble != "" {
		text := e.trouble
		e.trouble = ""
		return state{State: "unkept", Text: shown.Text(text, mostLetters, mostLines)}
	}
	if e.Prompt != "" {
		return e.carry(stopping)
	}
	if !e.absent {
		told := e.try(stopping)
		if told.State != "absent" {
			return told
		}
	}
	if told := e.put(stopping); told.State != "sent" {
		return told
	}
	return e.try(stopping)
}

// try logs in with the key and nothing else. "absent" is its own word for a key that is not there and can be sent.
func (e *errand) try(stopping context.Context) state {
	for wrong := range keyTries {
		log, entered, ended := e.trial(stopping, wrong > 0)
		found := read(log, e.Print)
		// Words about a login are none without one.
		found.loggedIn = found.loggedIn && entered
		switch {
		case found.unverified:
			return e.judge(stopping, found)
		case found.loggedIn && ended.code != 0:
			return state{State: "ended"}
		case found.loggedIn && e.sent:
			return state{State: "done"}
		case found.loggedIn:
			return state{State: "there"}
		case ended.asked == "prompt":
			return state{State: "prompt"}
		case ended.asked == "cancelled":
			return state{State: "closed"}
		case found.knows && !found.loggedIn && !found.turnedDown && ended.asked == "given" && !ended.slow:
			// The password did not open the key.
			continue
		case found.knows && !ended.slow:
			return state{State: "refused"}
		case found.heldOff:
			return state{State: "heldoff"}
		case ended.slow:
			return state{State: "unreached"}
		case found.methods == nil:
			return stuck(found)
		case e.sent:
			return state{State: "refused"}
		case !slices.Contains(found.methods, "publickey"):
			return state{State: "nokeys"}
		case !found.takesPasswords():
			return state{State: "keysonly"}
		}
		e.absent = true
		return state{State: "absent"}
	}
	return state{State: "unlocked"}
}

// put sends the public part, for which the password of the account is asked.
func (e *errand) put(stopping context.Context) state {
	said, ended := e.install(stopping)
	if ended.code == 0 && !ended.slow {
		e.absent, e.sent = false, true
		return state{State: "sent"}
	}
	switch word, text, _ := strings.Cut(ended.asked, " "); {
	case word == "cancelled", word == "prompt":
		return state{State: word}
	case word == "odd":
		return state{State: "odd", Text: shown.Text(text, mostLetters, mostLines)}
	case word == "more", word == "given" && strings.Contains(said, ": Permission denied ("):
		return state{State: "password"}
	case word == "given" && ended.slow:
		// It may have been sent.
		e.absent = false
		return state{State: "unreached"}
	case word == "given":
		e.absent = false
		return state{State: "failed", Text: shown.Text(said, mostLetters, mostLines)}
	}
	// It did not come as far as the password. A trial says why, as it did the first time.
	e.absent = false
	if told := e.try(stopping); told.State != "absent" {
		return told
	}
	return state{State: "failed", Text: shown.Text(said, mostLetters, mostLines)}
}

// stuck tells of a computer with which it did not come as far as a login.
func stuck(found findings) state {
	told := state{State: "unreached", Text: shown.Text(found.reason, mostLetters, mostLines)}
	if found.connected && told.Text != "" && !strings.Contains(found.reason, "timed out") {
		told.State = "cutoff"
	}
	return told
}

// judge tells what there is to a fingerprint that ssh did not take. Why it did not is only known from its log, where
// the other computer can write as well. So the computer is asked for its fingerprint again, and what the files here
// have for it decides.
func (e *errand) judge(stopping context.Context, found findings) state {
	untrusted := state{State: "untrusted", Text: shown.Text(found.reason, mostLetters, mostLines)}
	kept, err := e.known(stopping)
	if err != nil {
		return state{State: "unsure", Text: shown.Text(err.Error(), mostLetters, mostLines)}
	}
	usual := marked(kept, "")
	met, line := e.meet(stopping)
	alike := func(one entry) bool { return met != nil && one.Print == met.Print }
	switch {
	case met == nil && len(kept) > 0, slices.ContainsFunc(marked(kept, takenBack), alike):
		return untrusted
	case met == nil, slices.ContainsFunc(usual, alike):
		// It shows none now, or the right one, whatever was said before.
		return stuck(found)
	case len(usual) > 0:
		return e.compare(met, usual)
	case len(marked(kept, signer)) > 0:
		return state{State: "unsure", Text: signed}
	case e.to.asks:
		return state{State: "unsure", Text: asking}
	case e.to.known == "":
		return state{State: "unsure", Text: unplain}
	case leadsNowhere(e.to.known):
		return state{State: "unsure", Text: nowhere}
	}
	e.met = line
	return state{State: "unknown", Shown: met}
}

// meet asks the computer for its fingerprint, and returns that and the line by which it would be known, or nil. Nothing
// is trusted by it.
func (e *errand) meet(stopping context.Context) (*fingerprint, []byte) {
	path := filepath.Join(e.folder, "met")
	os.Remove(path)
	e.collect(stopping, path)
	line, err := os.ReadFile(path)
	if err != nil || len(line) == 0 || bytes.IndexByte(line, '\n') != len(line)-1 {
		return nil, nil
	}
	// Looked up by the name that the files here are searched for, so that the line is known to have that one.
	found, err := e.entries(stopping, path)
	if err != nil || len(found) != 1 || found[0].mark != "" {
		return nil, nil
	}
	return &found[0].fingerprint, line
}

// trust writes down the fingerprint that was shown, as the person says that it is the right one. When the computer got
// another one here meanwhile nothing is written, and the next trial finds that.
func (e *errand) trust(stopping context.Context) {
	line := e.met
	e.met = nil
	kept, err := e.known(stopping)
	if err == nil && len(kept) == len(marked(kept, takenBack)) {
		err = addLine(e.to.known, line)
	}
	if err != nil {
		e.trouble = err.Error()
	}
}

// compare tells of a computer that shows another fingerprint than the ones that are kept.
func (e *errand) compare(met *fingerprint, kept []entry) state {
	told := state{State: "changed", Shown: met, Forgets: true}
	e.offending = nil
	for _, one := range kept {
		if len(told.Kept) < mostKept {
			told.Kept = append(told.Kept, one.fingerprint)
		}
		if !slices.Contains(e.offending, one.path) {
			e.offending = append(e.offending, one.path)
			// Those of the whole computer are not the person's to change.
			told.Forgets = told.Forgets && writable(one.path)
		}
	}
	return told
}
