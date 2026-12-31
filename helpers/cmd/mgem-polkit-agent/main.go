// SPDX-License-Identifier: GPL-3.0-or-later

// Command mgem-polkit-agent is the polkit agent of the session, for PolkitRequests.qml. polkit
// asks it when a program wants to do something for the whole computer. polkit's own helper checks
// the password or the finger; this passes on what is typed and keeps nothing.
//
// Whenever something changes it prints a line with a JSON object, the request that is shown:
//
//	id        its number, or 0 when there is none, and then nothing else is given
//	message   what is to be done, in the words of polkit
//	action    the name polkit has for it
//	people    the names of those who may allow it
//	person    which of them is asked, counted from 0
//	question  what PAM asks, or empty
//	secret    whether the answer is not to be shown
//	checking  whether an answer is being checked
//	finger    whether the fingerprint reader waits
//	trouble   "password" or "finger" when that was wrong, "check" when nothing could be checked, or empty
//	said      what else PAM has said
//
// Each line of its input is an object with the "id" and one of "answer", a text, with the
// "question" that was shown, "person", a number, and "refuse". One with "dark" alone tells whether
// the screens are off. It ends with its input, with 1 when the bus goes, and with 3 when there is
// none: then there is no polkit either, and nobody who asks.
//
// PAM takes a finger before the password, so a request can have two checks, one that waits for
// the finger and one that starts when a password was given. A check that is left while it asks for
// a password counts as a wrong one where accounts are locked after a few of them (pam_faillock).
// So fprintd is asked first whether the finger has a chance, and without that no check starts
// before there is a password. Only the person whose session it is is asked for a finger: fprintd
// wants an administrator to allow a look at those of others.
//
// What is typed is only ever in the two rooms of room.go, from the input to polkit's helper. No
// other program of the person can look into this one, and no crash writes its memory down. The
// kernel sees to the first from the very start where the person may run the program's file but not
// read it, which is how the package installs it.
package main

import (
	"errors"
	"fmt"
	"io"
	"os"
	"syscall"

	"mgem/helpers/internal/dbus"
	"mgem/helpers/internal/lines"
)

// maxLine is how long a line of the input may be. An answer has at most maxAnswer bytes, and the
// question, which comes back with it, at most what PAM allows.
const maxLine = 16 << 10

// maxRequest is how large a request of polkit's may be. It has the whole command line of what pkexec
// is to run, for which Linux allows about 2 MiB.
const maxRequest = 4 << 20

var errNoBus = errors.New("there is no system bus")

func main() {
	if err := run(os.Stdin, os.Stdout); err != nil {
		fmt.Fprintln(os.Stderr, err)
		if errors.Is(err, errNoBus) {
			os.Exit(3)
		}
		os.Exit(1)
	}
}

func run(in io.Reader, out io.Writer) error {
	if err := closeMemory(); err != nil {
		return err
	}
	line, err := newRoom(maxLine)
	if err != nil {
		return err
	}
	held, err := newRoom(maxAnswer + 1)
	if err != nil {
		return err
	}
	bus, err := dbus.System()
	if err != nil {
		return fmt.Errorf("%w: %w", errNoBus, err)
	}
	defer bus.Close()
	a := newAgent(bus, lines.Unblocked(out), held)
	bus.Wanted = a.wants
	bus.MaxBody = maxRequest
	return a.serve(bus.Read, in, line)
}

// closeMemory keeps what is typed out of what a crash leaves on the disk, and keeps the person's
// other programs from reading it here, with a debugger or in /proc.
func closeMemory() error {
	if err := syscall.Setrlimit(syscall.RLIMIT_CORE, &syscall.Rlimit{}); err != nil {
		return fmt.Errorf("a limit for crashes: %w", err)
	}
	if _, _, failure := syscall.RawSyscall(syscall.SYS_PRCTL, syscall.PR_SET_DUMPABLE, 0, 0); failure != 0 {
		return fmt.Errorf("closing the memory: %w", failure)
	}
	return nil
}
