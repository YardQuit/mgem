// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"context"
	"encoding/json"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"syscall"
	"testing"
	"time"
)

// standInForPrompt puts a script in the place of mgem-prompt, which has the log of ssh as $log, and returns the folder
// and the job for it.
func standInForPrompt(t *testing.T, what, script string) (string, string) {
	folder, _ := standIn(t, "exit 1", "exit 1")
	was := promptProgram
	t.Cleanup(func() { promptProgram = was })
	promptProgram = filepath.Join(folder, "prompt")
	os.WriteFile(promptProgram, []byte("#!/usr/bin/bash\nlog=\"$6\"\n"+
		"printf '%s\\n' \"$*\" >> \"$XDG_RUNTIME_DIR/called\"\n"+
		"tell() { echo \"MGEM-PROMPT $*\"; }\n"+script), 0o700)
	asked, _ := json.Marshal(job{Prompt: what, Name: "Shed", Host: "box"})
	return folder, string(asked) + "\n"
}

// waited returns a talk that passes over what is not waited with.
func waited(t *testing.T, begin string) func(string) state {
	next := talk(t, begin)
	return func(answer string) state {
		one := next(answer)
		for one.State == "reached" {
			one = next("\n")
		}
		return one
	}
}

func TestThePromptIsAskedAbout(t *testing.T) {
	folder, begin := standInForPrompt(t, "put", `tell reached; tell item a; tell item "  b"; tell ask
read -r answer; tell item "$answer"; tell done`)
	next := waited(t, begin)
	if one := next(""); one.State != "asked" || one.Text != "a\n  b" || one.Turn != 1 {
		t.Fatalf("%+v", one)
	}
	if one := next("1 yes\n"); one.State != "done" || one.Text != "yes" {
		t.Errorf("%+v", one)
	}
	called, _ := os.ReadFile(filepath.Join(folder, "called"))
	if words := string(called); strings.Count(words, "\n") != 1 || !strings.HasPrefix(words, "carry put Shed -v -E ") ||
		!strings.Contains(words, " -o "+strict+" ") || !strings.HasSuffix(words, " -p 22 -- box\n") {
		t.Errorf("%q", words)
	}
}

// What was meant for something else is no yes.
func TestOnlyAYesIsOne(t *testing.T) {
	told, in, err := os.Pipe()
	if err != nil {
		t.Fatal(err)
	}
	defer told.Close()
	e := &errand{carrying: &carrying{answers: in}}
	answers, over := make(chan string), make(chan error, 1)
	go func() { over <- e.follow(context.Background(), state{State: "asked", Turn: 2}, answers) }()
	for _, answer := range []string{"2 again", "2 same", "2 forget", "1 yes", "yes", "2 Yes", "2 yes ", "2 yes"} {
		select {
		case answers <- answer:
		case <-over:
			t.Fatalf("taken before %q", answer)
		}
	}
	<-over
	in.Close()
	if said, _ := io.ReadAll(told); string(said) != "yes\n" || !e.carrying.agreed {
		t.Errorf("%q", said)
	}
}

func TestHowThePromptEnds(t *testing.T) {
	const ways = `echo "debug1: Authentications that can continue: `
	const turnedAway = ways + `publickey,password" > "$log"; tell unreached; exit 1`
	for name, one := range map[string]struct{ what, script, want, text string }{
		"there already":    {"put", "tell reached; tell item x; tell done", "there", "x"},
		"taken away":       {"remove", "tell reached; tell item x; tell done", "done", "x"},
		"failed there":     {"put", "tell reached; tell item x; tell failed; exit 1", "failed", "x"},
		"ended here":       {"put", "tell reached; tell item x; tell broken y z; exit 1", "halted", "y z"},
		"before the login": {"put", "tell broken y; exit 1", "halted", "y"},
		"without a word": {"put", "tell reached; exit 1", "halted",
			"mgem-prompt has ended. How far it got is not known"},
		"not reached":    {"put", `echo "no route" > "$log"; tell unreached; exit 1`, "unreached", "no route"},
		"by no password": {"put", ways + `publickey" > "$log"; exit 1`, "keysonly", ""},
		"hung up after a login": {"put", `echo 'Authenticated to x using "none".' > "$log"; exit 1`, "halted",
			"Shed has ended the connection right after the login. Nothing is changed"},
		"with no question asked": {"put", turnedAway, "failed", ""},
		"wants more than a key": {"put", ways + `publickey" > "$log"
echo 'Authenticated using "publickey" with partial success.' >> "$log"
echo "debug1: Authentications that can continue: password" >> "$log"; tell unreached; exit 1`, "refused", ""},
	} {
		_, begin := standInForPrompt(t, one.what, one.script)
		if got := waited(t, begin)(""); got.State != one.want || got.Text != one.text {
			t.Errorf("%s: %+v", name, got)
		}
	}
}

// patient sets how long a step may take, for one test.
func patient(t *testing.T, time time.Duration) {
	was := patience
	patience = time
	t.Cleanup(func() { patience = was })
}

// Until the other computer has answered there is a limit here, and then the one of mgem-prompt.
func TestHowLongThePromptMayTake(t *testing.T) {
	patient(t, 300*time.Millisecond)
	_, begin := standInForPrompt(t, "put", "exec sleep 20")
	begun := time.Now()
	if one := waited(t, begin)(""); one.State != "unreached" || time.Since(begun) > 10*time.Second {
		t.Errorf("%+v after %v", one, time.Since(begun))
	}
	_, begin = standInForPrompt(t, "put", "tell reached; sleep 1.5; tell ask; read -r answer")
	if one := waited(t, begin)(""); one.State != "asked" {
		t.Errorf("%+v", one)
	}
}

func TestALogOfSSHWithoutEnd(t *testing.T) {
	_, begin := standInForPrompt(t, "put", `head -c 2000000 /dev/zero > "$log"; exec sleep 20`)
	begun := time.Now()
	if one := waited(t, begin)(""); one.State != "unreached" || time.Since(begun) > 10*time.Second {
		t.Errorf("%+v after %v", one, time.Since(begun))
	}
}

// ends looks whether the process is gone whose number a stand-in has written to a file, and waits for it so long.
func ends(t *testing.T, file string, most time.Duration) {
	t.Helper()
	number, _ := os.ReadFile(file)
	process, err := strconv.Atoi(strings.TrimSpace(string(number)))
	if err != nil {
		t.Fatal(err)
	}
	for begun := time.Now(); ; time.Sleep(100 * time.Millisecond) {
		// One that has ended and that nobody has waited for is still listed.
		about, err := os.ReadFile(fmt.Sprintf("/proc/%d/stat", process))
		if err != nil || strings.Contains(string(about), ") Z ") {
			return
		}
		if time.Since(begun) >= most {
			break
		}
	}
	syscall.Kill(process, syscall.SIGKILL)
	t.Error("it runs on")
}

func TestNothingOfThePromptRunsOn(t *testing.T) {
	folder, begin := standInForPrompt(t, "put", `echo $$ > "$XDG_RUNTIME_DIR/one"; tell reached; tell ask
trap 'sleep 0.5; exit' TERM; while :; do sleep 0.1; done`)
	in, answers := io.Pipe()
	told, out := io.Pipe()
	over := make(chan bool)
	go func() {
		run(context.Background(), []string{"/askpass"}, in, out)
		close(over)
	}()
	go io.WriteString(answers, begin)
	states := json.NewDecoder(told)
	for one := (state{}); one.State != "asked"; {
		if err := states.Decode(&one); err != nil {
			t.Fatal(err)
		}
	}
	go io.Copy(io.Discard, told)
	answers.Close()
	<-over
	// mgem-put-key ends then, so it has to be gone by now.
	ends(t, filepath.Join(folder, "one"), 0)

	folder, begin = standInForPrompt(t, "put", `sleep 60 > /dev/null 2>&1 & echo $! > "$XDG_RUNTIME_DIR/two"
tell reached; tell done`)
	if one := waited(t, begin)(""); one.State != "there" {
		t.Errorf("%+v", one)
	}
	ends(t, filepath.Join(folder, "two"), 5*time.Second)
}

func TestWithoutTheProgramForThePrompt(t *testing.T) {
	_, begin := standInForPrompt(t, "put", "")
	os.Remove(promptProgram)
	if one := waited(t, begin)(""); one.State != "halted" || !strings.Contains(one.Text, "mgem-prompt is missing") {
		t.Errorf("%+v", one)
	}
}

func TestJobs(t *testing.T) {
	for _, one := range []job{{}, {Prompt: "install", Host: "h", Name: "n"}, {Prompt: "put", Name: "n"},
		{Prompt: "put", Host: "h"},
		{Host: "h", Key: "k", Line: "l", Print: "p"}, {Host: "h", Key: "/k", Line: "l"}} {
		if one.whole() {
			t.Errorf("%+v is taken", one)
		}
	}
}
