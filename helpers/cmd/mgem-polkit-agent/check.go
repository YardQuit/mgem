// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"bufio"
	"errors"
	"fmt"
	"io"
	"net"
	"os"
	"os/exec"
	"regexp"
	"strings"
	"syscall"
	"time"
)

// helperSocket is where polkit's helper is since its version 126, started by systemd.
const helperSocket = "/run/polkit/agent-helper.socket"

// helperPrograms are where it is as a program that runs as root, which is how it was before, and
// still is where there is no such socket.
var helperPrograms = []string{"/usr/lib/polkit-1/polkit-agent-helper-1", "/usr/libexec/polkit-1/polkit-agent-helper-1"}

// maxSaid is how long a line of the helper may be. PAM's own limit for a text is 512 bytes.
const maxSaid = 16 << 10

// The words by which PAM's modules are told apart. The helper speaks English, whatever the
// language of the session.
var (
	fingerWords   = regexp.MustCompile(`(?i)\b(finger|thumb|fingerprint)\b`)
	passwordWords = regexp.MustCompile(`(?i)\bpassword\b`)
)

// check is one conversation with PAM about one person, through polkit's helper. The helper tells
// polkit itself when the person was right, so what it says here only counts for what is shown.
type check struct {
	// request is nil once it is over or was left, and then nothing is heard of it.
	request *request
	helper  *helper
	// finger is whether it waits for one, and answered whether it has not judged its last answer yet.
	finger, answered bool
	// hoping is whether it was begun for a finger and has not asked for one yet.
	hoping bool
	// asks is whether there is a question, and open whether its answer may be shown.
	asks, open bool
	question   string
}

// startCheck begins a check of the person who is asked. When it cannot, that is told as its end.
func startCheck(r *request, hoping bool) *check {
	c := &check{request: r, hoping: hoping}
	a := r.agent
	h, err := startHelper(r.people[r.person].name, r.cookie)
	if err != nil {
		fmt.Fprintln(os.Stderr, "polkit's helper cannot be asked:", err)
		a.after(0, func() { c.completed(false) })
		return c
	}
	c.helper = h
	go h.listen(func(line string) {
		a.do <- func() { c.heard(line) }
	}, func() {
		a.do <- func() { c.completed(false) }
	})
	return c
}

// takesPassword reports whether it asks for a password, and not for something else such as the
// number of a key.
func (c *check) takesPassword() bool { return !c.open && passwordWords.MatchString(c.question) }

// answer writes a line to the helper. When that fails, whoever listens to it sees its end.
func (c *check) answer(line []byte) {
	c.asks, c.question, c.open = false, "", false
	c.answered = true
	c.helper.in.Write(line)
}

// leave lets go of it. What it still says is not heard.
func (c *check) leave() {
	c.request = nil
	if c.helper != nil {
		c.helper.close()
	}
}

func (c *check) completed(gained bool) {
	if r := c.request; r != nil {
		c.leave()
		r.completed(c, gained)
	}
}

// heard takes a line of the helper.
func (c *check) heard(line string) {
	if c.request == nil {
		return
	}
	kind, text, _ := strings.Cut(line, " ")
	text = shortened(strings.TrimSpace(unescaped(text)))
	switch kind {
	case "PAM_PROMPT_ECHO_OFF", "PAM_PROMPT_ECHO_ON":
		if c.hoping {
			// The reader was free, so PAM is not set up for fingers.
			c.request.agent.fingers = false
		}
		c.finger, c.answered = false, false
		c.asks, c.question, c.open = true, text, kind == "PAM_PROMPT_ECHO_ON"
		c.request.asked(c)
	case "PAM_TEXT_INFO", "PAM_ERROR_MSG":
		finger := fingerWords.MatchString(text)
		c.finger = c.finger || finger
		c.hoping = c.hoping && !finger
		c.request.told(c, text, finger, kind == "PAM_ERROR_MSG")
	case "SUCCESS":
		c.completed(true)
	case "FAILURE":
		c.completed(false)
	default:
		fmt.Fprintln(os.Stderr, "polkit's helper said something that is not known here")
		c.completed(false)
	}
}

// unescaped returns a text of the helper as it was before GLib's g_strescape, which writes a
// backslash and a letter, or up to three figures, for what is not plain.
func unescaped(text string) string {
	var plain strings.Builder
	for at := 0; at < len(text); at++ {
		if text[at] != '\\' || at+1 == len(text) {
			plain.WriteByte(text[at])
			continue
		}
		at++
		number, end := 0, at
		for end < len(text) && end < at+3 && text[end] >= '0' && text[end] <= '7' {
			number = number<<3 | int(text[end]-'0')
			end++
		}
		if end > at {
			plain.WriteByte(byte(number))
			at = end - 1
		} else if which := strings.IndexByte("bfnrtv", text[at]); which >= 0 {
			plain.WriteByte("\b\f\n\r\t\v"[which])
		} else {
			plain.WriteByte(text[at])
		}
	}
	return strings.ToValidUTF8(plain.String(), "\uFFFD")
}

// helper is polkit's, which runs as root and asks PAM. It takes lines on in and answers on out.
type helper struct {
	in  io.WriteCloser
	out io.ReadCloser
	// program is nil for one that systemd has started.
	program *exec.Cmd
}

// startHelper has the helper check an account for the request that polkit calls cookie. That is
// written to it and is no argument, which every program could see.
func startHelper(account, cookie string) (*helper, error) {
	if account == "" {
		return nil, errors.New("there is no such account")
	}
	first := cookie + "\n"
	var h *helper
	socket, err := net.DialTimeout("unix", helperSocket, time.Second)
	if err == nil {
		h, first = &helper{in: socket, out: socket}, account+"\n"+first
	} else if h, err = startProgram(account); err != nil {
		return nil, err
	}
	if _, err := io.WriteString(h.in, first); err != nil {
		h.close()
		return nil, err
	}
	return h, nil
}

func startProgram(account string) (*helper, error) {
	path := helperPrograms[0]
	for _, one := range helperPrograms {
		if _, err := os.Stat(one); err == nil {
			path = one
			break
		}
	}
	program := exec.Command(path, account)
	// What it says is told apart by English words.
	program.Env = []string{"LANG=C"}
	program.Stderr = os.Stderr
	in, err := program.StdinPipe()
	if err != nil {
		return nil, err
	}
	out, err := program.StdoutPipe()
	if err != nil {
		return nil, err
	}
	return &helper{in: in, out: out, program: program}, program.Start()
}

// listen hands on each line of the helper, and then that it has ended, also when it was closed.
func (h *helper) listen(said func(line string), ended func()) {
	reader := bufio.NewReaderSize(h.out, maxSaid)
	for {
		line, err := reader.ReadSlice('\n')
		if err != nil {
			break
		}
		said(string(line[:len(line)-1]))
	}
	ended()
	if h.program != nil {
		h.program.Wait()
	}
}

// close ends the conversation, whatever the helper is doing.
func (h *helper) close() {
	h.in.Close()
	h.out.Close()
	if h.program != nil {
		h.program.Process.Signal(syscall.SIGTERM)
	}
}
