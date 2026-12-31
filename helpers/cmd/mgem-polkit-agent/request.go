// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"os"
	"slices"
	"time"

	"mgem/helpers/internal/dbus"
	"mgem/helpers/internal/typed"
)

// request is something that polkit wants to have allowed.
type request struct {
	agent *agent
	// call is what polkit waits for an answer to.
	call                    *dbus.Message
	id                      int
	message, action, cookie string
	people                  []account
	// person is which of them is asked.
	person int
	checks []*check
	// holding is whether there is an answer that no check has asked for yet.
	holding       bool
	trouble, said string
}

// state is a request as the window is told of it.
type state struct {
	ID       int      `json:"id"`
	Message  string   `json:"message"`
	Action   string   `json:"action"`
	People   []string `json:"people"`
	Person   int      `json:"person"`
	Question string   `json:"question"`
	Secret   bool     `json:"secret"`
	Checking bool     `json:"checking"`
	Finger   bool     `json:"finger"`
	Trouble  string   `json:"trouble"`
	Said     string   `json:"said"`
}

func (r *request) state() state {
	s := state{
		ID: r.id, Message: r.message, Action: r.action, Person: r.person, Secret: true, Checking: r.checking(),
		Finger:  slices.ContainsFunc(r.checks, func(c *check) bool { return c.finger }),
		Trouble: r.trouble, Said: r.said,
	}
	for _, one := range r.people {
		s.People = append(s.People, one.shown)
	}
	if asking := r.asking(); asking != nil {
		s.Question, s.Secret = asking.question, !asking.open
	}
	return s
}

// asking returns the check that has a question, or nil.
func (r *request) asking() *check {
	if at := slices.IndexFunc(r.checks, func(c *check) bool { return c.asks }); at >= 0 {
		return r.checks[at]
	}
	return nil
}

func (r *request) checking() bool {
	return r.holding || slices.ContainsFunc(r.checks, func(c *check) bool { return c.answered })
}

func (r *request) wantsFinger() bool {
	return r == r.agent.shown && r.agent.fingers && !r.agent.dark && len(r.checks) == 0 && !r.holding &&
		r.people[r.person].uid == uint32(os.Getuid())
}

// start begins a check. hoping is whether it is for a finger.
func (r *request) start(hoping bool) {
	r.checks = append(r.checks, startCheck(r, hoping))
}

// answer takes what was typed below a question.
func (r *request) answer(text []byte, question string) {
	if r.checking() || typed.Find(text, '\n') >= 0 || typed.Find(text, 0) >= 0 {
		return
	}
	// The question can have changed on the way.
	asking := r.asking()
	if asking != nil && question != asking.question && (question != "" || !asking.takesPassword()) {
		return
	}
	r.trouble, r.said = "", ""
	if !r.agent.held.put(text) {
		r.trouble = "check"
		return
	}
	r.holding = true
	if asking != nil {
		r.give(asking)
	} else {
		r.start(false)
	}
}

// give hands the answer that is held to a check.
func (r *request) give(to *check) {
	to.answer(r.agent.held.line())
	r.letGo()
}

// letGo forgets the answer that is held.
func (r *request) letGo() {
	if r.holding {
		r.holding = false
		r.agent.held.wipe()
	}
}

// choose has another of the people asked.
func (r *request) choose(person int) {
	if person < 0 || person >= len(r.people) || person == r.person {
		return
	}
	r.drop()
	r.person = person
	r.trouble, r.said = "", ""
	r.agent.after(time.Second, func() { r.agent.seekFor(r) })
}

// drop lets go of the answer and of all checks.
func (r *request) drop() {
	r.letGo()
	checks := r.checks
	r.checks = nil
	for _, one := range checks {
		one.leave()
	}
}

// asked is told that a check has a question.
func (r *request) asked(c *check) {
	if r.holding {
		if c.takesPassword() {
			r.give(c)
		} else {
			r.letGo()
		}
	}
	r.agent.show()
}

// told is told what a check says, whether that is about a finger, and whether it is an error.
func (r *request) told(c *check, text string, finger, wrong bool) {
	switch {
	// Which finger is stored is nobody else's business, so its words are not passed on.
	case finger && wrong:
		r.trouble = "finger"
	case finger:
		// The check for a password has taken the reader. The next one finds it taken and asks.
		if r.holding && len(r.checks) == 1 {
			r.start(false)
		}
	case !c.finger:
		r.said = text
	}
	r.agent.show()
}

// completed is told how a check ended.
func (r *request) completed(c *check, gained bool) {
	if gained {
		r.agent.end(r, !isLocked())
		return
	}
	if at := slices.Index(r.checks, c); at >= 0 {
		r.checks = slices.Delete(r.checks, at, at+1)
	}
	switch {
	case c.answered:
		r.trouble = "password"
		if len(r.checks) == 0 {
			r.seek(seekTries)
		}
	case r.holding && !slices.ContainsFunc(r.checks, func(c *check) bool { return !c.finger }):
		// It ended before it asked, so the answer has nowhere to go.
		r.letGo()
		r.trouble = "check"
	case len(r.checks) == 0:
		r.trouble = "check"
	}
	r.agent.show()
}
