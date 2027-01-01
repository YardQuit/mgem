// SPDX-License-Identifier: GPL-3.0-or-later

// Command mgem-put-key puts the public part of an SSH key on another computer and tries the login with that key, or has
// mgem-prompt put the prompt of Bash there or take it away:
// mgem-put-key ASKPASS, the program that asks the person for passwords, which go from there to ssh and never come here.
//
// Its input begins with a JSON object on one line, which job describes. It prints a JSON object on each line: a
// "state", how the settings of SSH lead there ("account", "address" and "port"), and a "turn". It waits after each
// state but "there" and "done", with which it ends, for a line with the turn, a space and a word:
//
//	unknown    the computer was not met before; "shown" has its "kind" and "print"    same
//	changed    it has another fingerprint than the ones in "kept"; "forgets" is
//	           whether they can be forgotten                                          forget
//	asked      the prompt can be put there; "text" is what that computer says of it   yes
//
// All others can be followed by "again":
//
//	untrusted  ssh does not take its fingerprint, though none is kept that differs; "text" is why
//	unsure     its fingerprint cannot be judged or kept here; "text" is why
//	unkept     the file with the fingerprints could not be changed; "text" is why
//	there      the key logged in, and nothing was sent
//	done       the key was put there and logged in
//	password   that was not the password of the account
//	unlocked   the key is there, and its own password was wrong three times
//	closed     the key is there, and its password was not given
//	cancelled  the password of the account was not given
//	prompt     the window for passwords cannot be shown
//	odd        the computer asked for something else, which is the "text"
//	keysonly   it takes no passwords
//	nokeys     it takes no keys
//	refused    the key was put there and did not log in; for the prompt, a key was taken and more is wanted after it
//	ended      the key logged in, and the computer ended that with an error
//	halted     the work with the prompt ended; "text" is why, in words of this computer
//	unreached  there was no answer, or none in time; "text" is what ssh said, if anything
//	cutoff     it answers, and ssh and it do not come to terms; "text" is why
//	heldoff    it takes no more tries for a while
//	failed     the key could not be put there; "text" is what was said
//	settings   ssh does not take its settings; "text" is what it said
//
// "unknown" and "changed" are decided by the files of fingerprints here, and "there", "done" and "ended" by a login
// that ssh itself has seen. The others, and every "text" that is not of "unsure", "unkept" or "settings", can be what
// the other computer wants to be read, also one that stands in the way. None of them asks for a yes or a password.
//
// "done" has what the computer says of the prompt as its "text", and so has "there", when there was nothing to do. In
// between comes "reached", without a turn and not to be answered: the login for the prompt is done.
//
// It gives up, and ends what it has started, when its input is closed.
package main

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"math/rand/v2"
	"os"
	"os/signal"
	"path/filepath"
	"runtime"
	"slices"
	"strings"
	"syscall"

	"mgem/helpers/internal/lines"
)

// mostLine is how long a line of the input can be. The public part of a key is in the first one.
const mostLine = 1 << 16

// job is what is to be done. ssh.py has looked at each part of it.
type job struct {
	// Key is the file with the secret part, which only ssh opens, Line the public part and Print its fingerprint.
	Key, Line, Print string
	// Label is what the key is called, and Name what the computer is.
	Label, Name string
	// Host is a name in the settings of SSH or an address. Account and Port are empty where the settings say them.
	Host, Account, Port string
	// Prompt is "put" or "remove" where it is the prompt that is meant. There is no key then.
	Prompt string
}

// whole is whether it says what is to be done, and where.
func (j *job) whole() bool {
	if j.Prompt != "" {
		return (j.Prompt == "put" || j.Prompt == "remove") && j.Host != "" && j.Name != ""
	}
	return filepath.IsAbs(j.Key) && j.Print != "" && j.Line != "" && j.Host != ""
}

func main() {
	// What a crash leaves on the disk is not to have a password, and the programs that are started take this over.
	if err := syscall.Setrlimit(syscall.RLIMIT_CORE, &syscall.Rlimit{}); err != nil {
		fmt.Fprintln(os.Stderr, "mgem-put-key:", err)
		os.Exit(1)
	}
	// What is started here is told to end when this thread does, which so has to be the one that lasts.
	runtime.LockOSThread()
	stopping, stop := signal.NotifyContext(context.Background(), syscall.SIGTERM, syscall.SIGINT)
	defer stop()
	if err := run(stopping, os.Args[1:], os.Stdin, os.Stdout); err != nil {
		fmt.Fprintln(os.Stderr, "mgem-put-key:", err)
		os.Exit(1)
	}
}

// run returns nil when the key logs in there, or the prompt is there or gone as it is to be.
func run(stopping context.Context, arguments []string, in io.Reader, out io.Writer) error {
	if len(arguments) != 1 || !filepath.IsAbs(arguments[0]) {
		return errors.New("usage: mgem-put-key ASKPASS, the path of the program that asks for passwords")
	}
	stopping, giveUp := context.WithCancel(stopping)
	defer giveUp()
	given := make(chan string)
	go lines.Read(in, mostLine, given)
	first, open := <-given
	if !open {
		return errors.New("nothing to do")
	}
	var wanted job
	if err := json.Unmarshal([]byte(first), &wanted); err != nil {
		return err
	}
	if !wanted.whole() {
		return errors.New("a job without a computer, or without a key or the prompt")
	}
	folder, leave, err := workplace()
	if err != nil {
		return err
	}
	defer leave()
	answers := newest(given, giveUp)
	e := &errand{job: wanted, askpass: arguments[0], folder: folder}
	e.progress = func(word string) { json.NewEncoder(out).Encode(state{State: word}) }
	defer e.hangUp()
	for turn := 1; ; turn++ {
		told := e.next(stopping)
		if stopping.Err() != nil {
			return errors.New("given up")
		}
		told.Turn = turn
		if err := json.NewEncoder(out).Encode(told); err != nil {
			return err
		}
		if told.State == "there" || told.State == "done" {
			return nil
		}
		if err := e.follow(stopping, told, answers); err != nil {
			return err
		}
	}
}

// workplace makes a folder in memory, and returns its path and what takes it away. It is named and locked as those of
// keeping.py, which takes away the ones that a killed program has left.
func workplace() (string, func(), error) {
	memory := os.Getenv("XDG_RUNTIME_DIR")
	if !filepath.IsAbs(memory) {
		return "", nil, errors.New("there is no folder in memory (XDG_RUNTIME_DIR)")
	}
	path := filepath.Join(memory, fmt.Sprintf("mgem-keys-%08x", rand.Uint32()))
	if err := os.Mkdir(path, 0o700); err != nil {
		return "", nil, err
	}
	hold, err := os.Open(path)
	if err == nil {
		err = syscall.Flock(int(hold.Fd()), syscall.LOCK_EX|syscall.LOCK_NB)
	}
	if err != nil {
		os.Remove(path)
		return "", nil, err
	}
	return path, func() {
		os.RemoveAll(path)
		hold.Close()
	}, nil
}

// newest passes on the last line that came, so that one waits for whoever asks and none holds up the reading. At the
// end of the input it calls atEnd.
func newest(given <-chan string, atEnd func()) <-chan string {
	last := make(chan string, 1)
	go func() {
		defer atEnd()
		for line := range given {
			select {
			case <-last:
			default:
			}
			last <- line
		}
	}()
	return last
}

// follow waits for the answer to a state and does what it says. One to an earlier state, or that the state does not
// have, is passed over: a press that was meant for something else decides nothing.
func (e *errand) follow(stopping context.Context, told state, answers <-chan string) error {
	for {
		select {
		case <-stopping.Done():
			return errors.New("given up")
		case line := <-answers:
			word, meant := strings.CutPrefix(line, fmt.Sprint(told.Turn, " "))
			switch {
			case !meant:
			case word == "same" && told.State == "unknown":
				e.trust(stopping)
				return nil
			case word == "forget" && told.State == "changed" && told.Forgets:
				e.forget(stopping)
				return nil
			case word == "yes" && told.State == "asked":
				e.carrying.agree()
				return nil
			case word == "again" && !slices.Contains([]string{"unknown", "changed", "asked"}, told.State):
				return nil
			}
		}
	}
}
