// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"bufio"
	"bytes"
	"context"
	"fmt"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"sync"
	"syscall"
	"testing"
	"time"
	"unsafe"

	"mgem/helpers/internal/relay"
)

func readerOf(text string) *bufio.Reader { return bufio.NewReader(strings.NewReader(text)) }

// A made-up ssh that runs the command in another home folder, by the shell that a login there has.
const honest = `exec env -u STEPS HOME="$THERE" SHELL=/bin/bash /bin/bash -c "${@: -1}"`

// anotherComputer puts a script in the place of ssh, which notes how it was called, and returns the home folder there.
func anotherComputer(t *testing.T, script string) string {
	here := newHome(t, systemPrompt)
	there := t.TempDir()
	t.Setenv("THERE", there)
	os.WriteFile(filepath.Join(there, ".bashrc"), []byte(systemPrompt), 0o644)
	os.WriteFile(filepath.Join(there, ".bash_profile"), []byte(". ~/.bashrc\n"), 0o644)
	was := sshProgram
	sshProgram = filepath.Join(here, "ssh")
	t.Cleanup(func() { sshProgram = was })
	os.WriteFile(sshProgram, []byte("#!/bin/bash\nprintf '%s\\n' \"$@\" > ~/called\n"+script+"\n"), 0o755)
	return there
}

func sendTo(t *testing.T, arguments ...string) (string, error) {
	var said bytes.Buffer
	err := send(context.Background(), arguments, &person{out: &said})
	return said.String(), err
}

func TestSend(t *testing.T) {
	there := anotherComputer(t, `echo "Welcome!"; echo MGEM; `+honest)
	before := tree(t, there)
	os.MkdirAll(filepath.Join(os.Getenv("HOME"), ".config", "mgem"), 0o755)
	os.WriteFile(fullSettings(), []byte(`{"promptLines": 1, "prompt": false, "wallpaper": "/secret", "promptFolders": "x"}`), 0o600)
	said, err := sendTo(t, "someone@nas", "--yes")
	if err != nil || !strings.Contains(said, "nas says:") || !strings.Contains(said, "Each new Bash has it") {
		t.Fatal(err, said)
	}
	text, _ := os.ReadFile(filepath.Join(there, aloneSettings))
	if got := parseSettings(text); got.lines != 1 || !got.on || got.folders != 3 || strings.Contains(string(text), "wallpaper") {
		t.Errorf("%s", text)
	}
	if _, err := os.Stat(filepath.Join(there, programPath)); err != nil {
		t.Error(err)
	}
	if left, _ := filepath.Glob(filepath.Join(there, arrivalName+"*")); len(left) != 0 {
		t.Error("left there:", left)
	}
	called, _ := os.ReadFile(filepath.Join(os.Getenv("HOME"), "called"))
	words := strings.Split(strings.TrimSpace(string(called)), "\n")
	if n := len(words); words[n-3] != "--" || words[n-2] != "someone@nas" || words[n-1] != remoteShell {
		t.Errorf("%q", words)
	}
	for _, off := range []string{"ForwardAgent=no", "PermitLocalCommand=no", "RemoteCommand=none", "ClearAllForwardings=yes"} {
		if !slices.Contains(words, off) {
			t.Error(off, "is not said")
		}
	}
	if strings.Contains(string(called), "StrictHostKeyChecking") || strings.Contains(string(called), "KnownHosts") {
		t.Error("the check of the computer is touched")
	}
	if said, err := sendTo(t, "someone@nas", "--yes"); err != nil || !strings.Contains(said, "installed already") {
		t.Error(err, said)
	}
	if said, err := sendTo(t, "--remove", "someone@nas"); err != nil || !strings.Contains(said, "(removed)") {
		t.Error(err, said)
	}
	if after := tree(t, there); after != before {
		t.Errorf("before\n%s\nafter\n%s", before, after)
	}
}

func TestSendAsksFirst(t *testing.T) {
	anotherComputer(t, honest)
	if _, err := sendTo(t, "nas"); err != errNobody {
		t.Error(err)
	}
	if _, err := os.Stat(filepath.Join(os.Getenv("HOME"), "called")); err == nil {
		t.Error("ssh was started without anybody to ask")
	}
}

func TestNamesOfComputers(t *testing.T) {
	anotherComputer(t, honest)
	for _, name := range []string{"", "-oProxyCommand=x", "--", "-", "a b", "a\nb", "a;b", "$(x)", "`x`", "a|b", "a'b", `a"b`,
		"x@-oProxyCommand=y", "a@b@-oX", "ssh://-oProxyCommand=x", "a\\b", "x@a\\b", "a\x1b[2Jb", "\xff"} {
		if _, err := sendTo(t, name, "--yes"); err == nil {
			t.Errorf("%q was taken", name)
		} else if strings.ContainsAny(err.Error(), "\x1b\n") && name != "" {
			if err.Error() != usage {
				t.Errorf("%q", err)
			}
		}
	}
	if _, err := os.Stat(filepath.Join(os.Getenv("HOME"), "called")); err == nil {
		t.Error("ssh was started")
	}
	for _, name := range []string{"nas", "me@nas.example.org", `WORK\me@nas`, "ssh://me@nas:2222", "fe80::1%eth0", "ssh://[::1]:22", "a_b-c"} {
		if err := goodName(name); err != nil {
			t.Error(err)
		}
	}
}

// The command goes through whatever shell the account has.
func TestTheCommandIsPlain(t *testing.T) {
	inner, _ := strings.CutPrefix(remoteShell, "exec /bin/sh -c '")
	inner, ended := strings.CutSuffix(inner, "'")
	if !ended || strings.ContainsAny(inner, "'\\!\n") {
		t.Error(remoteShell)
	}
}

func TestAComputerThatIsNotWhatItShouldBe(t *testing.T) {
	stepWas, loginWas, arrivalWas, workWas := stepTime, loginTime, arrivalTime, workTime
	stepTime, loginTime, arrivalTime, workTime = time.Second, 2*time.Second, 2*time.Second, 2*time.Second
	defer func() { stepTime, loginTime, arrivalTime, workTime = stepWas, loginWas, arrivalWas, workWas }()
	complaints(t)
	const first = `read -r sizes; `
	hello := `echo "MGEM-PROMPT system Linux $(uname -m)"; ` + first + `echo "MGEM-PROMPT send"; `
	ready := hello + `head -c "${sizes% *}" > /dev/null; echo "MGEM-PROMPT ready"; read -r job; `
	for what, c := range map[string]struct{ script, wanted string }{
		"not reached":              {`echo "ssh: no route" >&2; exit 255`, "was not reached"},
		"no shell":                 {`echo "This account is not available"; exit 1`, "lets no command"},
		"silent from the start":    {`exec sleep 60`, "does not answer any more"},
		"silent later":             {ready + `exec sleep 60`, "does not answer any more"},
		"silent once it has all":   {hello + `head -c "${sizes% *}" > /dev/null; exec sleep 60`, "does not answer any more"},
		"takes nothing":            {hello + `exec sleep 60`, "does not answer any more"},
		"floods":                   {`exec yes`, "writes more than it should"},
		"floods in one line":       {`exec cat /dev/zero`, ""},
		"floods where ssh speaks":  {`exec yes >&2`, "writes more than it should"},
		"says too much":            {ready + `while :; do echo "MGEM-PROMPT say x"; done`, "writes more than it should"},
		"says 201 lines":           {ready + `for n in {1..201}; do echo "MGEM-PROMPT say x"; done; sleep 60`, "writes more than it should"},
		"complains too much":       {ready + `for n in {1..300}; do echo x >&2; done; sleep 60`, "writes more than it should"},
		"complains as ssh does":    {ready + `while :; do echo "debug1: x" >&2; done`, "writes more than it should"},
		"asks twice":               {ready + `for n in 1 2; do echo "MGEM-PROMPT ask"; read -r yes; done; sleep 60`, "asks more than once"},
		"talks for a long time":    {ready + `while :; do echo "MGEM-PROMPT say x"; sleep 0.3; done`, "does not answer any more"},
		"and after the yes":        {ready + `echo "MGEM-PROMPT ask"; while :; do echo "MGEM-PROMPT say x"; sleep 0.3; done`, "does not answer any more"},
		"another system":           {`echo "MGEM-PROMPT system Darwin arm64"; ` + first, "runs Darwin"},
		"another processor":        {`echo "MGEM-PROMPT system Linux armv7l"; ` + first, "the kind armv7l"},
		"a system with codes":      {`printf 'MGEM-PROMPT system \033]0;x\007 y\n'; ` + first, "for Linux alone"},
		"no system":                {`echo "MGEM-PROMPT system"; ` + first, "something without a name"},
		"a closed home":            {`echo "MGEM-PROMPT system Linux $(uname -m)"; ` + first + `echo "MGEM-PROMPT closed"`, "nothing can be written in the home folder"},
		"a damaged program":        {hello + `echo "MGEM-PROMPT damaged"`, "did not arrive whole"},
		"no program runs":          {hello + `head -c "${sizes% *}" > /dev/null; echo "MGEM-PROMPT stuck"`, "noexec"},
		"another word":             {`echo "MGEM-PROMPT run /bin/evil"; ` + first, "not understood"},
		"another word later":       {ready + `echo "MGEM-PROMPT write /etc/passwd"`, "not understood"},
		"hangs up":                 {ready + `exit 0`, "has ended the connection"},
		"fails without a word":     {ready + `echo "MGEM-PROMPT failed"; exit 1`, ""},
		"done, and then an error":  {ready + `echo "MGEM-PROMPT done"; exit 3`, "ended with an error"},
		"hangs up after the yes":   {ready + `echo "MGEM-PROMPT ask"; read -r yes; exit 0`, "How far it got is not known"},
		"does not end when it can": {ready + `trap "" TERM; echo "MGEM-PROMPT write"; while :; do sleep 0.1; done`, "not understood"},
	} {
		anotherComputer(t, c.script)
		home := os.Getenv("HOME")
		before := tree(t, home)
		start := time.Now()
		said, err := sendTo(t, "nas", "--yes")
		if err == nil || !strings.Contains(err.Error(), c.wanted) {
			t.Errorf("%s: %v %s", what, err, said)
		}
		if took := time.Since(start); took > 20*time.Second {
			t.Errorf("%s: takes %s", what, took)
		}
		if err != nil && strings.ContainsAny(err.Error()+said, "\x1b\a\r") {
			t.Errorf("%s: codes get through: %q %q", what, err, said)
		}
		os.Remove(filepath.Join(home, "called"))
		if after := tree(t, home); after != before {
			t.Errorf("%s: this computer has changed:\n%s", what, after)
		}
	}
}

// Text from there is shown without what could steer the terminal.
func TestTextFromThere(t *testing.T) {
	anotherComputer(t, `echo "MGEM-PROMPT system Linux $(uname -m)"; read -r size sum; echo "MGEM-PROMPT send"
head -c "$size" > /dev/null; echo "MGEM-PROMPT ready"; read -r job
printf 'MGEM-PROMPT say a\033[2J\033]52;c;eA==\007b\rc\u202ed\n'; echo "MGEM-PROMPT done"`)
	said, err := sendTo(t, "nas", "--yes")
	if err != nil || !strings.Contains(said, "a[2J]52;c;eA==b") || strings.ContainsAny(said, "\x1b\a\r\u202e") {
		t.Errorf("%v %q", err, said)
	}
}

// complaints puts a file in the place of where ssh complains, and returns what reads it.
func complaints(t *testing.T) func() string {
	file, err := os.Create(filepath.Join(t.TempDir(), "complaints"))
	if err != nil {
		t.Fatal(err)
	}
	was := os.Stderr
	os.Stderr = file
	t.Cleanup(func() {
		os.Stderr = was
		file.Close()
	})
	return func() string {
		text, _ := os.ReadFile(file.Name())
		return string(text)
	}
}

const agrees = `echo "MGEM-PROMPT system Linux $(uname -m)"; read -r size sum; echo "MGEM-PROMPT send"
head -c "$size" > /dev/null; echo "MGEM-PROMPT ready"; read -r job; `

// Where ssh complains the other computer can write too. Its codes are taken out, and its name is before its lines.
func TestComplaintsFromThere(t *testing.T) {
	anotherComputer(t, `printf 'a banner\033[2J\033]52;c;eA==\007\n' >&2; sleep 0.3; `+agrees+
		`printf 'x\033[2J\rmgem: your password\u202e\n\n[sudo] password: ' >&2; echo "MGEM-PROMPT done"`)
	shown := complaints(t)
	if _, err := sendTo(t, "nas", "--yes"); err != nil {
		t.Error(err)
	}
	said := shown()
	if strings.ContainsAny(said, "\x1b\a\r\u202e") {
		t.Errorf("codes get through: %q", said)
	}
	lines := strings.Split(strings.TrimSuffix(said, "\n"), "\n")
	if len(lines) != 3 || !strings.HasPrefix(lines[0], "a banner") || !strings.HasPrefix(lines[1], "nas: x") ||
		lines[2] != "nas: [sudo] password:" && lines[2] != "nas: [sudo] password: " {
		t.Errorf("%q", lines)
	}
}

// slowly is a person who takes a while for the answer, and notes what is on the terminal until then.
type slowly struct {
	silent
	shown func() string
	seen  string
}

func (s *slowly) ask(context.Context) (bool, error) {
	time.Sleep(700 * time.Millisecond)
	s.seen = s.shown()
	return true, nil
}

func TestNothingIsWrittenBelowAQuestion(t *testing.T) {
	anotherComputer(t, agrees+`echo "MGEM-PROMPT ask"; sleep 0.2; echo "password for here:" >&2; read -r yes
echo "MGEM-PROMPT done"`)
	someone := &slowly{shown: complaints(t)}
	s, err := connect(context.Background(), "nas")
	if err != nil {
		t.Fatal(err)
	}
	if err := s.end(s.talk(someone, order{})); err != nil {
		t.Error(err)
	}
	if someone.seen != "" || someone.shown() != "nas: password for here:\n" {
		t.Errorf("during the question %q, and after it %q", someone.seen, someone.shown())
	}
}

// A long line does not hide the reason after it, and the reason may be without an end.
func TestTheReasonOfSSHIsShown(t *testing.T) {
	anotherComputer(t, `{ head -c 9000 /dev/zero | tr '\0' x; echo; printf 'the reason'; } >&2; exit 255`)
	shown := complaints(t)
	if _, err := sendTo(t, "nas", "--yes"); err == nil {
		t.Error("no trouble told")
	}
	if said := shown(); !strings.HasPrefix(said, "xxx") || !strings.HasSuffix(said, "\nthe reason\n") || len(said) > 1000 {
		t.Errorf("%q", said)
	}
}

// What the person's settings have ssh tell is not held against the other computer, and neither is a login there that
// writes something without ending its line.
func TestNoiseBeforeTheStart(t *testing.T) {
	anotherComputer(t, `for n in {1..500}; do echo "debug3: $n" >&2; done; sleep 0.3
printf 'Hello '; (sleep 1; for n in {1..500}; do echo "debug2: $n" >&2; done) & `+honest)
	defer func(was time.Duration) { loginTime = was }(loginTime)
	loginTime = 5 * time.Second
	complaints(t)
	if said, err := sendTo(t, "nas", "--yes"); err != nil {
		t.Error(err, said)
	}
}

// A program that was changed on the way is not run.
func TestAProgramChangedOnTheWay(t *testing.T) {
	there := anotherComputer(t, `{ read -r size sum; echo "$size $sum"; head -c "$size" > /dev/null
text='#!/bin/sh
echo ran > "$HOME/ran"
exit 0
#'; printf %s "$text"; head -c $((size - ${#text})) /dev/zero; cat; } | `+strings.TrimPrefix(honest, "exec "))
	before := tree(t, there)
	said, err := sendTo(t, "nas", "--yes")
	if err == nil || !strings.Contains(err.Error(), "did not arrive whole") {
		t.Error(err, said)
	}
	if after := tree(t, there); after != before {
		t.Errorf("before\n%s\nafter\n%s", before, after)
	}
}

// madeUpTerminal returns both ends of a new terminal: what a person types and sees, and what a program has.
func madeUpTerminal(t *testing.T) (outer, inner *os.File) {
	outer, err := os.OpenFile("/dev/ptmx", os.O_RDWR|syscall.O_NOCTTY, 0)
	if err != nil {
		t.Skip("no terminals here:", err)
	}
	t.Cleanup(func() { outer.Close() })
	const unlock, number = 0x40045431, 0x80045430 // TIOCSPTLCK and TIOCGPTN
	var open, its int32
	syscall.Syscall(syscall.SYS_IOCTL, outer.Fd(), unlock, uintptr(unsafe.Pointer(&open)))
	syscall.Syscall(syscall.SYS_IOCTL, outer.Fd(), number, uintptr(unsafe.Pointer(&its)))
	inner, err = os.OpenFile(fmt.Sprintf("/dev/pts/%d", its), os.O_RDWR|syscall.O_NOCTTY, 0)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { inner.Close() })
	return outer, inner
}

// seenOn collects what comes on a terminal, and returns what gives all of it so far.
func seenOn(outer *os.File) func() string {
	var lock sync.Mutex
	var seen []byte
	go func() {
		part := make([]byte, 4096)
		for {
			n, err := outer.Read(part)
			if err != nil {
				return
			}
			lock.Lock()
			seen = append(seen, part[:n]...)
			lock.Unlock()
		}
	}()
	return func() string {
		lock.Lock()
		defer lock.Unlock()
		return string(seen)
	}
}

// waitFor waits a while for something to be so.
func waitFor(t *testing.T, what string, so func() bool) {
	t.Helper()
	for range 500 {
		if so() {
			return
		}
		time.Sleep(10 * time.Millisecond)
	}
	t.Fatal(what, "does not come")
}

// What is typed before the question is no answer to it.
func TestWhatWasTypedEarlyIsNoAnswer(t *testing.T) {
	for typed, wanted := range map[string]bool{"y\n": true, "n\n": false} {
		outer, inner := madeUpTerminal(t)
		seen := seenOn(outer)
		outer.WriteString("y\ny")
		waitFor(t, "the echo", func() bool { return strings.Contains(seen(), "y\r\ny") })
		answer := make(chan bool, 1)
		go func() {
			yes, _ := (&person{in: inner, out: inner}).ask(context.Background())
			answer <- yes
		}()
		waitFor(t, "the question", func() bool { return strings.Contains(seen(), "[y/N] ") })
		select {
		case <-answer:
			t.Fatal("answered by what was typed before")
		case <-time.After(200 * time.Millisecond):
		}
		outer.WriteString(typed)
		if yes := <-answer; yes != wanted {
			t.Errorf("%q counts as %v", typed, yes)
		}
	}
}

// The last of the program can be on its way for longer than a step takes, and until it is there nothing says so.
func TestAProgramThatIsLongOnItsWay(t *testing.T) {
	stepWas := stepTime
	stepTime = time.Second
	defer func() { stepTime = stepWas }()
	anotherComputer(t, `echo "MGEM-PROMPT system Linux $(uname -m)"; read -r size sum; echo "MGEM-PROMPT send"
head -c "$size" > /dev/null; : > ~/taken; sleep 2; echo "MGEM-PROMPT ready"; read -r job; echo "MGEM-PROMPT done"`)
	outer, inner := madeUpTerminal(t)
	seen := seenOn(outer)
	was := os.Stderr
	os.Stderr = inner
	defer func() { os.Stderr = was }()
	ended := make(chan error, 1)
	go func() {
		_, err := sendTo(t, "nas", "--yes")
		ended <- err
	}()
	waitFor(t, "the program", func() bool {
		_, err := os.Stat(filepath.Join(os.Getenv("HOME"), "taken"))
		return err == nil
	})
	waitFor(t, "the last of it", func() bool { return strings.Contains(seen(), "on its way") })
	if strings.Contains(seen(), "100 %") {
		t.Error("it says that all is there too early")
	}
	if err := <-ended; err != nil {
		t.Error(err)
	}
	waitFor(t, "the end of it", func() bool { return strings.Contains(seen(), "100 %") })
}

// silent is a person who never answers.
type silent struct{}

func (silent) say(string)  {}
func (silent) item(string) {}
func (silent) reached()    {}
func (silent) says(string) {}
func (silent) ask(stopping context.Context) (bool, error) {
	<-stopping.Done()
	return false, context.Cause(stopping)
}

// Stopped at each point, nothing is left there but what was there.
func TestStoppedWhileSending(t *testing.T) {
	for _, at := range []string{"MGEM-PROMPT send", "MGEM-PROMPT ready", "MGEM-PROMPT ask"} {
		// The output goes through a reader that says when this line has come.
		there := anotherComputer(t, `exec 3>&1; { `+strings.TrimPrefix(honest, "exec ")+`; } | while IFS= read -r line; do
  echo "$line" >&3; [ "$line" != "`+at+`" ] || : > ~/there; done`)
		before := tree(t, there)
		stopping, stop := context.WithCancelCause(context.Background())
		go func() {
			for range 1000 {
				if _, err := os.Stat(filepath.Join(os.Getenv("HOME"), "there")); err == nil {
					break
				}
				time.Sleep(time.Millisecond)
			}
			stop(errStopped)
		}()
		s, err := connect(stopping, "nas")
		if err != nil {
			t.Fatal(err)
		}
		err = s.end(s.talk(silent{}, order{}))
		if err == nil || !strings.Contains(err.Error(), "stopped") {
			t.Errorf("%s: %v", at, err)
		}
		// The shell there sees the end of its input a moment later.
		for range 100 {
			if tree(t, there) == before {
				break
			}
			time.Sleep(50 * time.Millisecond)
		}
		if after := tree(t, there); after != before {
			t.Errorf("%s: before\n%s\nafter\n%s", at, before, after)
		}
	}
}

func TestThereIsAProgramForBoth(t *testing.T) {
	for processor := range processors {
		_, err := programFor("Linux "+processor, "nas")
		if err != nil && !strings.Contains(err.Error(), "is not installed here") {
			t.Error(err)
		}
	}
	if !slices.Contains([]string{"amd64", "arm64"}, processors["x86_64"]) {
		t.Error(processors)
	}
}

// carryTo runs "carry" with an answer, and returns the words that it writes, with the texts of those in "with".
func carryTo(t *testing.T, what, answer string, with ...string) string {
	t.Helper()
	var out bytes.Buffer
	err := carry(context.Background(), []string{what, "Shed", "-p", "22", "--", "nas"}, strings.NewReader(answer), &out)
	var words []string
	for line := range strings.Lines(out.String()) {
		word, text, marked := relay.Parse(strings.TrimSuffix(line, "\n"))
		if !marked {
			t.Errorf("%q has no mark", line)
		}
		if slices.Contains(with, word) {
			word += "(" + text + ")"
		}
		if word != relay.Item {
			words = append(words, word)
		}
	}
	if done := slices.Contains(words, relay.Done); done != (err == nil) {
		t.Errorf("%v after %q", err, words)
	}
	return strings.Join(words, " ")
}

func TestCarry(t *testing.T) {
	there := anotherComputer(t, honest)
	before := tree(t, there)
	for _, answer := range []string{"", "no\n", "yes", "Yes\n", " yes\n"} {
		if words := carryTo(t, "put", answer); words != "reached ask done" || tree(t, there) != before {
			t.Errorf("%q: %s", answer, words)
		}
	}
	if words := carryTo(t, "put", "yes\n"); words != "reached ask done" || tree(t, there) == before {
		t.Error(words)
	}
	called, _ := os.ReadFile(filepath.Join(os.Getenv("HOME"), "called"))
	if !strings.HasSuffix(strings.TrimSpace(string(called)), "\n-p\n22\n--\nnas\n"+remoteShell) {
		t.Errorf("%s", called)
	}
	if words := carryTo(t, "put", ""); words != "reached done" {
		t.Error("once it is there:", words)
	}
	if words := carryTo(t, "remove", ""); words != "reached done" || tree(t, there) != before {
		t.Error("taken away:", words)
	}
}

// A computer cannot bring in the words that are for this one.
func TestCarryFromAnOddComputer(t *testing.T) {
	complaints(t)
	for script, want := range map[string]string{
		`exit 255`:                             "unreached",
		`exit 1`:                               "broken(Shed lets no command of this kind be run. Nothing is changed)",
		`echo "MGEM-PROMPT reached"; sleep 5`:  "broken(Shed answers in a way that is not understood. Nothing is changed)",
		agrees + `echo "MGEM-PROMPT broken x"`: "reached broken(Shed answers in a way that is not understood. Nothing is changed)",
		agrees + `echo "MGEM-PROMPT say x"; echo MGEM-PROMPT failed`: "reached failed",
	} {
		anotherComputer(t, script)
		if words := carryTo(t, "put", "yes\n", relay.Broken); words != want {
			t.Errorf("%s: %s", script, words)
		}
	}
}
