// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"bufio"
	"context"
	"errors"
	"fmt"
	"io"
	"os"
	"strings"
	"syscall"
	"unsafe"

	"mgem/helpers/internal/relay"
)

// talker is how "install" and "remove" speak with the person, who can be at another computer.
type talker interface {
	// say tells something in a sentence, and item shows one thing of a list or a line of a file.
	say(text string)
	item(text string)
	// ask waits for a yes or a no to doing what was told.
	ask(stopping context.Context) (bool, error)
}

// caller is a talker for who has asked "send" for something on another computer.
type caller interface {
	talker
	// reached is called when the computer has answered, and says before the first that it has to say.
	reached()
	says(computer string)
}

var errNobody = errors.New("there is no terminal to ask on; --yes does it without asking")

// person is a talker for whoever sits at this computer.
type person struct {
	in  io.Reader
	out io.Writer
	yes bool // whether the answer was given beforehand
	// where is what the question says of the place, such as " on nas".
	where string
}

func (p *person) say(text string)  { fmt.Fprintln(p.out, text) }
func (p *person) item(text string) { fmt.Fprintln(p.out, "  "+text) }

func (p *person) reached()             {}
func (p *person) says(computer string) { p.say(computer + " says:") }

func (p *person) ask(stopping context.Context) (bool, error) {
	if p.yes {
		return true, nil
	}
	if !p.watched() {
		return false, errNobody
	}
	forgetTyped(p.in)
	fmt.Fprintf(p.out, "Do this%s? [y/N] ", p.where)
	line, err := readLine(stopping, bufio.NewReader(p.in))
	if !strings.HasSuffix(line, "\n") {
		fmt.Fprintln(p.out)
	}
	answer := strings.ToLower(strings.TrimSpace(line))
	return answer == "y" || answer == "yes", err
}

// readLine returns the next line with its end, or what there is of it at the end of the input. It fails only when the
// program is stopped meanwhile.
func readLine(stopping context.Context, in *bufio.Reader) (string, error) {
	found := make(chan string, 1)
	go func() {
		line, _ := in.ReadString('\n')
		found <- line
	}()
	select {
	case line := <-found:
		return line, nil
	case <-stopping.Done():
		return "", context.Cause(stopping)
	}
}

// watched is whether somebody reads the question and can answer it.
func (p *person) watched() bool { return isTerminal(p.in) && isTerminal(p.out) }

// forgetTyped throws away what was typed on a terminal and not read yet. It was not meant for what is asked next.
func forgetTyped(in io.Reader) {
	const flush, input = 0x540B, 0 // TCFLSH and TCIFLUSH, which package syscall has not
	if file, ok := in.(*os.File); ok {
		syscall.Syscall(syscall.SYS_IOCTL, file.Fd(), flush, input)
	}
}

func isTerminal(end any) bool {
	file, ok := end.(*os.File)
	if !ok {
		return false
	}
	var size [4]uint16
	_, _, errno := syscall.Syscall(syscall.SYS_IOCTL, file.Fd(), syscall.TIOCGWINSZ, uintptr(unsafe.Pointer(&size)))
	return errno == 0
}

// wire is a talker for a person whom another program speaks with: "send" at another computer, where session reads the
// lines, or mgem-put-key at this one.
type wire struct {
	in  *bufio.Reader
	out io.Writer
}

func (w *wire) tell(word, text string) {
	fmt.Fprintln(w.out, relay.Line(word, text))
}

func (w *wire) say(text string)  { w.tell(relay.Say, text) }
func (w *wire) item(text string) { w.tell(relay.Item, text) }

func (w *wire) reached()    { w.tell(relay.Reached, "") }
func (w *wire) says(string) {}

// The answer is a line. When the connection ends it is no.
func (w *wire) ask(stopping context.Context) (bool, error) {
	w.tell(relay.Ask, "")
	line, err := readLine(stopping, w.in)
	return line == relay.Yes+"\n", err
}
