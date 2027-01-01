// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"bufio"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"runtime"
	"slices"
	"strings"
	"sync"
	"sync/atomic"
	"syscall"
	"time"

	"mgem/helpers/internal/lines"
	"mgem/helpers/internal/relay"
	"mgem/helpers/internal/shown"
)

// A test puts others in their place.
var (
	sshProgram = "/usr/bin/ssh"
	// loginTime is how long ssh may take until the other computer runs a command, with the time in which the person
	// is asked for a password. stepTime is how long that computer may take for each step until the program runs there,
	// and workTime how long that one may take in all until it asks, and again after the answer. arrivalTime is how
	// long the last of the program may be on its way, as ssh takes up to 2 MB before they are sent.
	loginTime   = 5 * time.Minute
	stepTime    = time.Minute
	arrivalTime = 5 * time.Minute
	workTime    = 2 * time.Minute
)

// What the other computer may write in all, how long a line of it can be, and how many lines of it are shown, those
// that come where ssh complains counted by themselves.
const (
	mostWritten = 256 << 10
	mostLine    = 4096
	mostShown   = 200
)

// sshOptions are on the one run of ssh. The rest is as the person's settings have it: the check of the other computer
// above all, the keys, and a connection that is open already. None of these loosens anything. They leave out what
// would take the input, write into the output, or let the other computer reach back.
var sshOptions = []string{
	"-o", "RequestTTY=no", "-o", "RemoteCommand=none", "-o", "SessionType=default", "-o", "StdinNull=no",
	"-o", "ForkAfterAuthentication=no", "-o", "ControlMaster=no", "-o", "PermitLocalCommand=no",
	"-o", "ForwardAgent=no", "-o", "ForwardX11=no", "-o", "ClearAllForwardings=yes", "-o", "Compression=yes",
}

// arrivalName begins the name of the folder in the home folder there in which the program arrives.
const arrivalName = ".mgem-prompt-"

// remoteShell is the whole command for the other computer, and the same for every one. It says what system that is,
// takes the size and the sum of a program and then the program, and runs it if it is whole. Each step waits to be
// answered, as some programs read more than they are to. The folder that it makes goes at its end. The empty line comes
// first as what is set up for a login there may have written something without ending its line.
//
// The login shell there can be any, so there is nothing in it that one of them would take for its own inside single
// quotes: no single quote, backslash, exclamation mark or end of a line.
var remoteShell = "exec /bin/sh -c '" + strings.Join([]string{
	`d=;`,
	`clean() { [ -z "$d" ] || rm -rf -- "$d"; };`,
	`trap clean EXIT; trap "exit 1" HUP INT TERM PIPE;`,
	`umask 077;`,
	`echo; echo "` + relay.Mark + relay.System + ` $(uname -s) $(uname -m)";`,
	`read -r size sum || exit 1;`,
	`d=$(mktemp -d "$HOME/` + arrivalName + `XXXXXXXX" 2> /dev/null) || { echo "` + relay.Mark + relay.Closed + `"; exit 1; };`,
	`echo "` + relay.Mark + relay.Send + `";`,
	`head -c "$size" 2> /dev/null > "$d/mgem-prompt";`,
	`[ "$(sha256sum < "$d/mgem-prompt")" = "$sum  -" ] || { echo "` + relay.Mark + relay.Damaged + `"; exit 1; };`,
	`chmod 700 "$d/mgem-prompt";`,
	`"$d/mgem-prompt" receive;`,
	`code=$?;`,
	`case $code in 126 | 127) echo "` + relay.Mark + relay.Stuck + `";; esac;`,
	`exit $code`,
}, " ") + "'"

// order is what "receive" is to do, which comes as one line of JSON.
type order struct {
	Remove   bool
	Settings json.RawMessage
}

// receive does on the other computer what "send" asks for.
func receive(stopping context.Context, in io.Reader, out io.Writer) error {
	w := &wire{in: bufio.NewReader(io.LimitReader(in, maxInput)), out: out}
	w.tell(relay.Ready, "")
	line, err := readLine(stopping, w.in)
	if err != nil {
		return err
	}
	if line == "" {
		// The connection has ended, so there is nobody to tell.
		return errTold
	}
	var wanted order
	if err := json.Unmarshal([]byte(line), &wanted); err != nil {
		return err
	}
	if wanted.Remove {
		err = remove(w)
	} else {
		err = install(stopping, w, parseSettings(wanted.Settings).forAnother())
	}
	if err != nil {
		w.say(err.Error())
		w.tell(relay.Failed, "")
		return errTold
	}
	w.tell(relay.Done, "")
	return nil
}

// errTold is for an error that has been told already.
var errTold = errors.New("")

// send has the prompt set up or taken away on another computer: COMPUTER [--remove] [--yes]. ssh asks what it has to
// ask on the terminal.
func send(stopping context.Context, arguments []string, here *person) error {
	computer, taking := "", false
	for _, argument := range arguments {
		switch {
		case argument == "--remove":
			taking = true
		case argument == "--yes":
			here.yes = true
		case computer == "":
			if err := goodName(argument); err != nil {
				return err
			}
			computer = argument
		default:
			return errors.New(usage)
		}
	}
	if computer == "" {
		return errors.New(usage)
	}
	if !taking && !here.yes && !here.watched() {
		return errNobody
	}
	here.where = " on " + computer
	return errand(stopping, here, computer, taking, "--", computer)
}

// carry does the same for a window, by way of mgem-put-key: put|remove COMPUTER WORD... The words are for ssh and end
// with where it is to go, COMPUTER is only what the person calls that, and package relay has what is said and answered.
func carry(stopping context.Context, arguments []string, in io.Reader, out io.Writer) error {
	w := &wire{in: bufio.NewReader(in), out: out}
	err := errand(stopping, w, arguments[1], arguments[0] == "remove", arguments[2:]...)
	switch {
	case err == nil:
		w.tell(relay.Done, "")
		return nil
	case err == errTold:
		w.tell(relay.Failed, "")
	case errors.Is(err, errUnreached):
		w.tell(relay.Unreached, "")
	default:
		w.tell(relay.Broken, err.Error())
	}
	return errTold
}

// errand does all of it over one run of the person's own ssh, which the words tell where to go. Nothing is taken from
// there but lines to show.
func errand(stopping context.Context, here caller, computer string, taking bool, words ...string) error {
	s, err := connect(stopping, computer, words...)
	if err != nil {
		return err
	}
	err = s.talk(here, order{Remove: taking, Settings: loadSettings().forAnother()})
	return s.end(err)
}

// goodName returns why this cannot be the name of a computer for ssh, or nil. It is never an option, and has nothing
// that a shell would act on, as a ProxyCommand in the person's settings can hand it to one.
func goodName(computer string) error {
	host := computer[strings.LastIndex(computer, "@")+1:]
	switch {
	case computer == "", strings.HasPrefix(computer, "-"), strings.HasPrefix(host, "-"), strings.Contains(computer, "//-"):
		return fmt.Errorf("%q is not the name of a computer", shown.Text(computer, 100, 1))
	case strings.ContainsFunc(computer, func(r rune) bool { return r <= ' ' || r == 0x7f || r == '\uFFFD' }),
		strings.ContainsAny(computer, "'\"`$;&<>|(){}*?!#~"),
		strings.Contains(host, `\`):
		return fmt.Errorf("%q has signs that the name of a computer does not have", shown.Text(computer, 100, 1))
	}
	return nil
}

// Why a session ends before its time.
var (
	errSilent = errors.New("does not answer any more")
	errFlood  = errors.New("writes more than it should")
	errClosed = errors.New("has ended the connection")
	// errUnreached is for an ssh that did not come as far as a command there.
	errUnreached = errors.New("was not reached")
)

// session is the one run of ssh.
type session struct {
	computer string
	command  *exec.Cmd
	in       io.WriteCloser
	// said are the lines of the other computer. complained is closed when those of ssh have all been shown.
	said       chan string
	complained chan struct{}
	stopping   context.Context
	stop       context.CancelCauseFunc
	// patience stops all of it when it runs out.
	patience *time.Timer
	shown    int
	// reached is whether the other computer has run the command.
	reached atomic.Bool
	// agreed is whether it was told to change something.
	agreed bool
	// terminal is held while a question is open, so that nothing is written below it that seems to belong to it.
	terminal sync.Mutex
}

// connect starts ssh with words that end with where it is to go. Its questions go to the terminal by themselves, or to
// the program in SSH_ASKPASS.
func connect(stopping context.Context, computer string, words ...string) (*session, error) {
	s := &session{computer: computer, said: make(chan string), complained: make(chan struct{})}
	s.stopping, s.stop = context.WithCancelCause(stopping)
	s.command = exec.CommandContext(s.stopping, sshProgram, slices.Concat(sshOptions, words, []string{remoteShell})...)
	// It gives the terminal back as it was, which one that is killed outright cannot.
	s.command.Cancel = func() error { return s.command.Process.Signal(syscall.SIGTERM) }
	s.command.WaitDelay = 3 * time.Second
	in, err := s.command.StdinPipe()
	if err != nil {
		return nil, err
	}
	out, err := s.command.StdoutPipe()
	if err != nil {
		return nil, err
	}
	complaints, err := s.command.StderrPipe()
	if err != nil {
		return nil, err
	}
	if err := s.command.Start(); err != nil {
		return nil, fmt.Errorf("ssh cannot be started: %w", err)
	}
	s.in = in
	s.patience = time.AfterFunc(loginTime, func() { s.stop(errSilent) })
	go lines.Read(s.limited(out), mostLine, s.said)
	go func() {
		defer close(s.complained)
		s.complain(s.limited(complaints))
	}()
	return s, nil
}

// complain shows what ssh complains of as it comes, without what could steer the terminal. The other computer can write
// there too. Once it has answered, its name is before each line and only so many are shown. Before that its lines cannot
// be told from those of ssh. Those that say what ssh does, when the person's settings want to know, can be more.
func (s *session) complain(from io.Reader) {
	in := bufio.NewReaderSize(from, mostLine)
	for count := 0; ; {
		line, more, err := in.ReadLine()
		if err != nil {
			return
		}
		text := shown.Text(string(line), 400, 1)
		for more && err == nil {
			_, more, err = in.ReadLine()
		}
		if s.reached.Load() {
			if !aboutSSH.MatchString(text) {
				count++
			}
			if count > mostShown {
				s.stop(errFlood)
				continue
			}
			if text != "" {
				text = s.computer + ": " + text
			}
		}
		if text != "" {
			s.terminal.Lock()
			fmt.Fprintln(os.Stderr, text)
			s.terminal.Unlock()
		}
	}
}

// aboutSSH is how ssh begins a line with a LogLevel of DEBUG. The other computer can write such lines too, and then it
// is mostWritten that ends them.
var aboutSSH = regexp.MustCompile("^debug[123]: ")

// limited reads what the other computer writes, and stops it all when that is too much.
func (s *session) limited(from io.Reader) io.Reader { return &limited{from, mostWritten, s.stop} }

type limited struct {
	from io.Reader
	room int
	stop context.CancelCauseFunc
}

func (l *limited) Read(into []byte) (int, error) {
	n, err := l.from.Read(into)
	if l.room -= n; l.room < 0 {
		l.stop(errFlood)
		return 0, errFlood
	}
	return n, err
}

// next waits for the next line with the mark, and returns its word and the rest. Other lines are passed over.
func (s *session) next() (word, text string, err error) {
	for {
		select {
		case line, more := <-s.said:
			if !more {
				if err := context.Cause(s.stopping); err != nil {
					return "", "", err
				}
				return "", "", errClosed
			}
			if word, text, marked := relay.Parse(line); marked {
				return word, text, nil
			}
		case <-s.stopping.Done():
			return "", "", context.Cause(s.stopping)
		}
	}
}

// expect waits for this word.
func (s *session) expect(wanted string) (string, error) {
	word, text, err := s.next()
	switch {
	case err != nil:
		return "", err
	case word == wanted:
		s.patience.Reset(stepTime)
		return text, nil
	case word == relay.Closed:
		return "", errors.New("nothing can be written in the home folder on " + s.computer +
			", or there is no room left")
	case word == relay.Damaged:
		return "", errors.New("the program did not arrive whole on " + s.computer +
			"; there may be no room left on its disk")
	case word == relay.Stuck:
		return "", errors.New("no program can be run from the home folder on " + s.computer +
			"; its disk may be mounted with noexec")
	}
	return "", errors.New(s.computer + " answers in a way that is not understood")
}

// talk goes through all steps, and ends without an error when the other computer says that it is done.
func (s *session) talk(here caller, wanted order) error {
	system, err := s.expect(relay.System)
	if err != nil {
		return err
	}
	s.reached.Store(true)
	here.reached()
	program, err := programFor(system, s.computer)
	if err != nil {
		return err
	}
	fmt.Fprintln(s.in, len(program), sumOf(program))
	if _, err := s.expect(relay.Send); err != nil {
		return err
	}
	if err := s.upload(program); err != nil {
		return err
	}
	if err := json.NewEncoder(s.in).Encode(wanted); err != nil {
		return err
	}
	s.agreed = wanted.Remove
	s.patience.Reset(workTime)
	here.says(s.computer)
	for asked := false; ; {
		word, text, err := s.next()
		if err != nil {
			return err
		}
		switch word {
		case relay.Say, relay.Item:
			if s.shown++; s.shown > mostShown {
				return errFlood
			}
			if word == relay.Item {
				text = "  " + shown.Text(text, 400, 1)
			} else {
				text = shown.Text(text, 400, 1)
			}
			here.item(text)
		case relay.Ask:
			if asked {
				return errors.New(s.computer + " asks more than once")
			}
			asked = true
			// A person takes the time that it takes.
			s.patience.Stop()
			s.terminal.Lock()
			yes, err := here.ask(s.stopping)
			s.terminal.Unlock()
			if err != nil {
				return err
			}
			s.patience.Reset(workTime)
			answer := "no"
			if yes {
				answer, s.agreed = relay.Yes, true
			}
			fmt.Fprintln(s.in, answer)
		case relay.Done:
			return nil
		case relay.Failed:
			return errTold
		default:
			return errors.New(s.computer + " answers in a way that is not understood")
		}
	}
}

// upload sends the program and waits until it runs there. It shows how far it is when a person is watching.
func (s *session) upload(program []byte) error {
	const step = 64 << 10
	show := func(string) {}
	if isTerminal(os.Stderr) {
		what := fmt.Sprintf("Sending the program to %s, %.1f MB", s.computer, float64(len(program))/1e6)
		// The longest is "on its way".
		show = func(how string) { fmt.Fprintf(os.Stderr, "\r%s: %-10s", what, how) }
		defer fmt.Fprintln(os.Stderr)
	}
	for at := 0; at < len(program); at += step {
		show(fmt.Sprintf("%d %%", 100*at/len(program)))
		if _, err := s.in.Write(program[at:min(at+step, len(program))]); err != nil {
			// The other computer may have said why it takes no more.
			break
		}
		s.patience.Reset(stepTime)
	}
	show("on its way")
	s.patience.Reset(arrivalTime)
	_, err := s.expect(relay.Ready)
	if err == nil {
		show("100 %")
	}
	return err
}

// end ends ssh, and returns what there is to tell of how it went.
func (s *session) end(err error) error {
	s.in.Close()
	if err != nil && err != errClosed && err != errTold {
		s.stop(err)
	}
	// What is left to be said is waited for. Something that ssh has started can keep its end open.
	const most = 10 * time.Second
	s.patience.Reset(most)
	select {
	case <-s.complained:
	case <-time.After(most):
	}
	go func() {
		for range s.said {
		}
	}()
	ended := s.command.Wait()
	s.patience.Stop()
	if cause := context.Cause(s.stopping); err == errClosed && cause != nil {
		err = cause
	}
	s.stop(nil)
	switch {
	case err == nil && ended != nil:
		return errors.New(s.computer + " said that it is done, and ended with an error")
	case err == nil, err == errTold:
		return err
	case err == errClosed && !s.reached.Load() && s.command.ProcessState.ExitCode() == 255:
		err = fmt.Errorf("%s %w", s.computer, errUnreached)
	case err == errClosed && !s.reached.Load():
		err = errors.New(s.computer + " lets no command of this kind be run")
	case err == errClosed, err == errSilent, err == errFlood:
		err = errors.New(s.computer + " " + err.Error())
	}
	if s.agreed {
		return fmt.Errorf("%w. How far it got is not known; run the same again", err)
	}
	return unchanged(err)
}

// The processors that there is a program for, by the names that "uname -m" has for them and those of Go.
var processors = map[string]string{"x86_64": "amd64", "aarch64": "arm64"}

// programFor returns the program for a computer that calls itself so, such as "Linux x86_64". That for a computer
// like this one is the one that runs, and the other lies beside it.
func programFor(system, computer string) ([]byte, error) {
	name, processor, _ := strings.Cut(system, " ")
	if name != "Linux" {
		return nil, fmt.Errorf("%s runs %s, and the prompt is for Linux alone", computer,
			orNothing(shown.Text(name, 40, 1)))
	}
	known, ok := processors[processor]
	if !ok {
		return nil, fmt.Errorf("%s has a processor of the kind %s, which there is no program for; "+
			"there is one for x86_64 and aarch64", computer, orNothing(shown.Text(processor, 40, 1)))
	}
	if known == runtime.GOARCH {
		return os.ReadFile("/proc/self/exe")
	}
	self, err := os.Executable()
	if err != nil {
		return nil, err
	}
	program, err := os.ReadFile(filepath.Join(filepath.Dir(self), "mgem-prompt."+processor))
	if errors.Is(err, os.ErrNotExist) {
		return nil, fmt.Errorf("%s is of the kind %s, and the program for that is not installed here", computer, processor)
	}
	return program, err
}

func orNothing(text string) string {
	if text == "" {
		return "something without a name"
	}
	return text
}
