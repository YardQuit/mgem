// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"bytes"
	"context"
	"errors"
	"fmt"
	"io/fs"
	"os"
	"os/exec"
	"path/filepath"
	"slices"
	"strings"
	"testing"
	"time"
)

// The program installs itself, which is this test here. So the test is the program when it is started as one. With
// KILLED_AT it ends at that step as if it were killed, and with STOPPED_AT it gets what C-c sends.
func TestMain(m *testing.M) {
	if len(os.Args) > 1 && slices.Contains([]string{"prompt", "preview", "install", "remove", "receive"}, os.Args[1]) {
		beforeStep = func(step string) {
			if note := os.Getenv("STEPS"); note != "" {
				file, _ := os.OpenFile(note, os.O_APPEND|os.O_CREATE|os.O_WRONLY, 0o600)
				fmt.Fprintln(file, step)
				file.Close()
			}
			if step == os.Getenv("KILLED_AT") {
				self, _ := os.FindProcess(os.Getpid())
				self.Kill()
				select {}
			}
			if step == os.Getenv("STOPPED_AT") {
				self, _ := os.FindProcess(os.Getpid())
				self.Signal(os.Interrupt)
				time.Sleep(100 * time.Millisecond)
			}
		}
		if os.Args[1] == "preview" && os.Getenv("DOES_NOT_RUN") != "" {
			os.Exit(1)
		}
		main()
		os.Exit(0)
	}
	packageFile = "/nonexistent"
	os.Exit(m.Run())
}

// newHome makes a home folder with a ~/.bashrc, unless that is "-", and goes by it.
func newHome(t *testing.T, rc string) string {
	if os.Getuid() == 0 {
		t.Skip("root's shell keeps the system's prompt")
	}
	home := t.TempDir()
	t.Setenv("HOME", home)
	t.Setenv("XDG_CONFIG_HOME", "")
	t.Setenv("DISTROBOX_HOST_HOME", "")
	t.Setenv("SHELL", "/bin/bash")
	if rc != "-" {
		os.WriteFile(filepath.Join(home, ".bashrc"), []byte(rc), 0o644)
		os.WriteFile(filepath.Join(home, ".bash_profile"), []byte(". ~/.bashrc\n"), 0o644)
	}
	return home
}

// tree returns everything in a folder with what it says, in lines.
func tree(t *testing.T, folder string) string {
	var found strings.Builder
	filepath.WalkDir(folder, func(path string, entry fs.DirEntry, err error) error {
		if err != nil {
			t.Fatal(err)
		}
		info, _ := entry.Info()
		text, _ := os.ReadFile(path)
		fmt.Fprintln(&found, strings.TrimPrefix(path, folder), info.Mode(), sumOf(text))
		return nil
	})
	return found.String()
}

func setUp(t *testing.T, settings []byte) (string, error) {
	var said bytes.Buffer
	err := install(context.Background(), &person{out: &said, yes: true}, settings)
	return said.String(), err
}

func takeAway(t *testing.T) string {
	var said bytes.Buffer
	if err := remove(&person{out: &said}); err != nil {
		t.Fatal(err)
	}
	return said.String()
}

const systemPrompt = "PS1='[\\u@\\h \\W]\\$ '\n"

func TestInstallAndRemoveLeaveNothing(t *testing.T) {
	for what, c := range map[string]struct {
		rc      string
		folders []string
	}{
		"a usual home":              {rc: systemPrompt},
		"an empty home":             {rc: "-"},
		"folders that are there":    {rc: systemPrompt, folders: []string{".local/bin", ".config/mgem"}},
		"a ~/.bashrc with one line": {rc: "\n"},
		"an empty ~/.bashrc":        {rc: ""},
	} {
		home := newHome(t, c.rc)
		for _, folder := range c.folders {
			os.MkdirAll(filepath.Join(home, folder), 0o755)
		}
		before := tree(t, home)
		said, err := setUp(t, defaults().forAnother())
		if err != nil {
			t.Fatal(what, err)
		}
		for _, wanted := range []string{"~/" + programPath, "~/" + scriptPath, "~/" + aloneSettings, string(accountLine)} {
			if !strings.Contains(said, wanted) {
				t.Errorf("%s: %q is not shown in %s", what, wanted, said)
			}
		}
		if c.rc == systemPrompt && !strings.Contains(said, "Each new Bash has it") {
			t.Errorf("%s: %s", what, said)
		}
		if c.rc == "-" && !strings.Contains(said, "with this line in ~/.bash_profile") {
			t.Errorf("%s: %s", what, said)
		}
		if said, err := setUp(t, defaults().forAnother()); err != nil || !strings.Contains(said, "installed already") {
			t.Errorf("%s: again: %v %s", what, err, said)
		}
		takeAway(t)
		if after := tree(t, home); after != before {
			t.Errorf("%s: before\n%s\nafter\n%s", what, before, after)
		}
		if said := takeAway(t); !strings.Contains(said, "not installed") {
			t.Errorf("%s: %s", what, said)
		}
	}
}

func TestNothingIsChangedWithoutAYes(t *testing.T) {
	home := newHome(t, systemPrompt)
	before := tree(t, home)
	var said bytes.Buffer
	if err := install(context.Background(), &person{in: strings.NewReader("y\n"), out: &said}, nil); !errors.Is(err, errNobody) {
		t.Error(err)
	}
	for _, answer := range []string{"", "no\n", "yes", "\n"} {
		said.Reset()
		w := &wire{in: readerOf(answer), out: &said}
		if err := install(context.Background(), w, nil); err != nil || !strings.Contains(said.String(), "Nothing is changed") {
			t.Errorf("%q: %v %s", answer, err, said.String())
		}
	}
	stopping, stop := context.WithCancelCause(context.Background())
	stop(errStopped)
	if err := install(stopping, &person{out: &said, yes: true}, nil); err == nil {
		t.Error("goes on after it was stopped")
	}
	if after := tree(t, home); after != before {
		t.Errorf("before\n%s\nafter\n%s", before, after)
	}
}

func TestWhatIsNotItsOwnStays(t *testing.T) {
	home := newHome(t, systemPrompt)
	program, script, prompt := filepath.Join(home, programPath), filepath.Join(home, scriptPath), filepath.Join(home, aloneSettings)
	os.MkdirAll(filepath.Dir(program), 0o755)
	other := filepath.Join(home, "other")
	os.WriteFile(other, []byte("precious"), 0o644)
	for _, put := range []func(){
		func() { os.WriteFile(program, []byte("somebody's"), 0o755) },
		func() { os.Symlink(other, program) },
		func() { os.Mkdir(program, 0o755) },
	} {
		put()
		before := tree(t, home)
		if _, err := setUp(t, nil); err == nil || !strings.Contains(err.Error(), "~/"+programPath) {
			t.Error(err)
		}
		if after := tree(t, home); after != before {
			t.Errorf("before\n%s\nafter\n%s", before, after)
		}
		if said := takeAway(t); !strings.Contains(said, "~/"+programPath+" stays") || tree(t, home) != before {
			t.Error(said)
		}
		os.Remove(program)
	}

	if _, err := setUp(t, defaults().forAnother()); err != nil {
		t.Fatal(err)
	}
	os.WriteFile(prompt, []byte(`{"promptLines": 1}`), 0o644)
	settings := defaults()
	settings.folders = 1
	if said, err := setUp(t, settings.forAnother()); err != nil || !strings.Contains(said, "changed by hand") {
		t.Error(err, said)
	}
	os.WriteFile(script, []byte("# mine\n"), 0o644)
	said := takeAway(t)
	for path, text := range map[string]string{prompt: `{"promptLines": 1}`, script: "# mine\n"} {
		if got, _ := os.ReadFile(path); string(got) != text || !strings.Contains(said, strings.TrimPrefix(path, home)+" stays") {
			t.Errorf("%s: %q %s", path, got, said)
		}
	}
	if _, err := os.Lstat(program); err == nil {
		t.Error("the program is left")
	}
	if got, _ := os.ReadFile(filepath.Join(home, ".bashrc")); string(got) != systemPrompt {
		t.Errorf("%q", got)
	}
}

// A record that says more than "install" writes leads to nothing else.
func TestARecordThatWasTamperedWith(t *testing.T) {
	home := newHome(t, systemPrompt)
	os.MkdirAll(filepath.Join(home, "empty"), 0o755)
	os.WriteFile(filepath.Join(home, "letter"), []byte("dear"), 0o644)
	os.MkdirAll(filepath.Join(home, filepath.Dir(recordPath)), 0o755)
	os.WriteFile(filepath.Join(home, recordPath), []byte("file "+sumOf([]byte("dear"))+
		" letter\nmade empty\nmade ../x\nmade .bashrc\nfile\n\nx"), 0o644)
	takeAway(t)
	for _, name := range []string{"empty", "letter", ".bashrc"} {
		if _, err := os.Lstat(filepath.Join(home, name)); err != nil {
			t.Error(err)
		}
	}
}

func TestANewVersionTakesThePlaceOfTheOld(t *testing.T) {
	home := newHome(t, systemPrompt)
	if _, err := setUp(t, defaults().forAnother()); err != nil {
		t.Fatal(err)
	}
	// As if an older one had been installed.
	old := []byte("#!/bin/sh\n")
	anew(filepath.Join(home, programPath), func([]byte) []byte { return old })
	noted, _ := os.ReadFile(filepath.Join(home, recordPath))
	now, _ := os.ReadFile("/proc/self/exe")
	os.WriteFile(filepath.Join(home, recordPath), bytes.Replace(noted, []byte(sumOf(now)), []byte(sumOf(old)), 1), 0o644)
	settings := defaults()
	settings.lines = 1
	said, err := setUp(t, settings.forAnother())
	if err != nil || strings.Count(said, "(replaced)") != 2 || strings.Contains(said, string(accountLine)) {
		t.Error(err, said)
	}
	if got, _ := os.ReadFile(filepath.Join(home, programPath)); !bytes.Equal(got, now) {
		t.Error("the old program is still there")
	}
	if loadSettings().lines != 1 {
		t.Error("the old settings are still there")
	}
	if got := tree(t, home); strings.Contains(got, ".part") {
		t.Error("left beside the files:", got)
	}
	takeAway(t)
	if got := tree(t, home); strings.Count(got, "\n") != 3 {
		t.Error(got)
	}
}

func TestAPromptOfOnesOwnIsTold(t *testing.T) {
	for _, rc := range []string{"PS1='mine> '\n", "theirs() { PS1='theirs> '; }\nPROMPT_COMMAND=theirs\n",
		systemPrompt + "theirs() { PS1='theirs> '; }\nPROMPT_COMMAND=(theirs)\n"} {
		newHome(t, rc)
		said, err := setUp(t, nil)
		if err != nil || !strings.Contains(said, "a prompt of its own, which stays") || strings.Contains(said, "Each new Bash") {
			t.Errorf("%q: %v %s", rc, err, said)
		}
	}
	// One that ends before the line is read, and one that never ends.
	newHome(t, systemPrompt+"return\n")
	if said, err := setUp(t, nil); err != nil || !strings.Contains(said, "ends before its last line") {
		t.Error(err, said)
	}
	defer func(was time.Duration) { trialTime = was }(trialTime)
	trialTime = time.Second
	newHome(t, systemPrompt+"sleep 60\n")
	if said, err := setUp(t, nil); err != nil || !strings.Contains(said, "did not show whether") {
		t.Error(err, said)
	}
	newHome(t, systemPrompt)
	t.Setenv("SHELL", "/bin/ash")
	trialTime = 10 * time.Second
	if said, err := setUp(t, nil); err != nil || !strings.Contains(said, "login shell of this account is /bin/ash") {
		t.Error(err, said)
	}
}

func TestWhatCannotBeSetUp(t *testing.T) {
	refused := func(what, wanted string) {
		t.Helper()
		home := os.Getenv("HOME")
		before := tree(t, home)
		if said, err := setUp(t, defaults().forAnother()); err == nil || !strings.Contains(err.Error(), wanted) ||
			!strings.HasSuffix(err.Error(), "Nothing is changed") {
			t.Errorf("%s: %v %s", what, err, said)
		}
		if after := tree(t, home); after != before {
			t.Errorf("%s: before\n%s\nafter\n%s", what, before, after)
		}
	}
	newHome(t, "echo 'open\n")
	refused("an open quote", "cannot read it to the end")
	home := newHome(t, systemPrompt)
	os.Chmod(filepath.Join(home, ".bashrc"), 0o444)
	refused("write-protected", "~/.bashrc is write-protected")
	home = newHome(t, "-")
	os.Symlink("nowhere", filepath.Join(home, ".bashrc"))
	refused("a dangling link", "leads nowhere")
	home = newHome(t, systemPrompt)
	os.Chmod(home, 0o555)
	refused("a closed home", "nothing can be written in the folder of ~/.bashrc")
	os.Chmod(home, 0o755)
	home = newHome(t, systemPrompt)
	os.Mkdir(filepath.Join(home, ".local"), 0o555)
	refused("a closed ~/.local", "cannot be written in")
	home = newHome(t, systemPrompt)
	os.WriteFile(filepath.Join(home, ".local"), nil, 0o644)
	refused("a file in the place of a folder", "not a directory")
	newHome(t, systemPrompt)
	isRoot = func() bool { return true }
	refused("root", "root's shell")
	isRoot = func() bool { return os.Getuid() == 0 }
	home, _ = homeFolder()
	unlock, _ := lockHome(home)
	refused("two at once", "another mgem-prompt")
	unlock()

	old := filepath.Join(t.TempDir(), "bash")
	os.WriteFile(old, []byte("#!/bin/sh\necho 5 0\n"), 0o755)
	if err := newEnough(context.Background(), old); err == nil || !strings.Contains(err.Error(), "5.0 is too old") {
		t.Error(err)
	}
	if err := newEnough(context.Background(), ""); err == nil {
		t.Error("no Bash is no trouble")
	}
	packageFile = os.Args[0]
	defer func() { packageFile = "/nonexistent" }()
	home = newHome(t, systemPrompt)
	before := tree(t, home)
	if said, err := setUp(t, nil); err != nil || !strings.Contains(said, "already, for every account") || tree(t, home) != before {
		t.Error(err, said)
	}
}

// bashIn starts Bash as a new terminal does in a home folder, and returns what it complains of and the prompt that the
// trial finds.
func bashIn(home string) (string, string) {
	command := exec.Command("/bin/bash", "-i", "-c", trialText, "bash", "")
	command.Env = append(os.Environ(), "HOME="+home, "TERM=xterm-256color")
	var complaints strings.Builder
	command.Stderr = &complaints
	out, _ := command.Output()
	_, found, _ := strings.Cut(string(out), "MGEM-TRIAL ")
	var kept []string
	for line := range strings.Lines(complaints.String()) {
		// Bash without a terminal says so at each start.
		if !strings.Contains(line, "job control") && !strings.Contains(line, "terminal process group") {
			kept = append(kept, line)
		}
	}
	return strings.Join(kept, ""), strings.TrimSpace(found)
}

// runIn runs the program in a home folder.
func runIn(home, what string, more ...string) error {
	self, _ := os.Executable()
	command := exec.Command(self, what)
	if what == "install" {
		command = exec.Command(self, what, "--yes")
	}
	command.Env = append(append(os.Environ(), "HOME="+home, "XDG_CONFIG_HOME=", "SHELL=/bin/bash"), more...)
	return command.Run()
}

// older makes of what is installed in a home folder what an older version would have left.
func older(home string) {
	record, _ := os.ReadFile(filepath.Join(home, recordPath))
	for path, mode := range map[string]fs.FileMode{programPath: 0o755, scriptPath: 0o644} {
		full := filepath.Join(home, path)
		text, _ := os.ReadFile(full)
		old := append(bytes.Clone(text), "\n# old\n"...)
		os.Remove(full)
		os.WriteFile(full, old, mode)
		record = bytes.Replace(record, []byte(sumOf(text)), []byte(sumOf(old)), 1)
	}
	os.WriteFile(filepath.Join(home, recordPath), record, 0o644)
}

// Killed or stopped before each of its steps, install, an update and remove leave a Bash that starts, and doing it
// again ends well.
func TestCutOffAtEachStep(t *testing.T) {
	for _, what := range []string{"install", "update", "remove"} {
		note := filepath.Join(t.TempDir(), "steps")
		home := newHome(t, systemPrompt)
		if what != "install" {
			runIn(home, "install")
		}
		if what == "update" {
			older(home)
		}
		if err := runIn(home, commandOf(what), "STEPS="+note); err != nil {
			t.Fatal(what, err)
		}
		text, _ := os.ReadFile(note)
		steps := strings.Split(strings.TrimSpace(string(text)), "\n")
		if len(steps) < 4 {
			t.Fatal(steps)
		}
		t.Run(what, func(t *testing.T) {
			for _, step := range steps {
				for _, how := range []string{"KILLED_AT", "STOPPED_AT"} {
					home := t.TempDir()
					os.WriteFile(filepath.Join(home, ".bashrc"), []byte(systemPrompt), 0o644)
					os.WriteFile(filepath.Join(home, ".bash_profile"), []byte(". ~/.bashrc\n"), 0o644)
					t.Run(how+" "+step, func(t *testing.T) {
						t.Parallel()
						cutOff(t, home, what, how, step)
					})
				}
			}
		})
	}
}

func commandOf(what string) string {
	if what == "update" {
		return "install"
	}
	return what
}

// cutOff does one of them in a home folder, ends it at a step, and looks at what is left.
func cutOff(t *testing.T, home, what, how, step string) {
	before := tree(t, home)
	if what != "install" {
		if err := runIn(home, "install"); err != nil {
			t.Fatal(err)
		}
	}
	if what == "update" {
		older(home)
	}
	installed := tree(t, home)
	err := runIn(home, commandOf(what), how+"="+step)
	if how == "KILLED_AT" && err == nil {
		t.Error("it was not killed")
	}
	complaints, prompt := bashIn(home)
	if complaints != "" {
		t.Error("Bash says", complaints)
	}
	if what == "update" && prompt != trialShown {
		t.Error("meanwhile the prompt is", prompt)
	}
	if what == "update" && how == "STOPPED_AT" && err != nil && tree(t, home) != installed {
		t.Errorf("it leaves\n%s\nof\n%s", tree(t, home), installed)
	}
	if what == "install" && how == "STOPPED_AT" && err != nil && tree(t, home) != before {
		t.Error("it leaves", tree(t, home))
	}
	// Forward, and back.
	if err := runIn(home, "install"); err != nil {
		t.Error("install again:", err)
	}
	if again := tree(t, home); strings.Contains(again, ".part") {
		t.Error("install again leaves", again)
	}
	if _, prompt := bashIn(home); prompt != trialShown {
		t.Error("then the prompt is", prompt)
	}
	if err := runIn(home, "remove"); err != nil {
		t.Error("remove:", err)
	}
	after := tree(t, home)
	if strings.Contains(after, ".part") || strings.Contains(after, "mgem-prompt") {
		t.Error("left:", after)
	}
	// Folders that were made just before it was killed are in no record.
	if how == "STOPPED_AT" && after != before {
		t.Errorf("before\n%s\nafter\n%s", before, after)
	}
}

// What fails between two files puts the old ones back, or names those that it cannot.
func TestAnUpdateThatFailsHalfWay(t *testing.T) {
	defer func() { beforeStep = func(string) {} }()
	update := func(at string, harm func()) error {
		beforeStep = func(step string) {
			if step == at {
				harm()
			}
		}
		defer func() { beforeStep = func(string) {} }()
		settings := defaults()
		settings.lines = 1
		_, err := setUp(t, settings.forAnother())
		return err
	}
	home := newHome(t, systemPrompt)
	if _, err := setUp(t, defaults().forAnother()); err != nil {
		t.Fatal(err)
	}
	older(home)
	before := tree(t, home)

	// A folder in the place of the last file.
	last, away := filepath.Join(home, aloneSettings), filepath.Join(t.TempDir(), "away")
	err := update("place "+aloneSettings, func() {
		os.Rename(last, away)
		os.Mkdir(last, 0o700)
	})
	os.Remove(last)
	os.Rename(away, last)
	if err == nil || !strings.HasSuffix(err.Error(), "Nothing is changed") || tree(t, home) != before {
		t.Errorf("%v\nbefore\n%s\nafter\n%s", err, before, tree(t, home))
	}

	// Folders that are closed meanwhile, so that what has its place already cannot be put back.
	folders := []string{filepath.Join(home, ".local/bin"), filepath.Join(home, ".local/share/mgem")}
	err = update("place "+scriptPath, func() {
		for _, folder := range folders {
			os.Chmod(folder, 0o500)
		}
	})
	for _, folder := range folders {
		os.Chmod(folder, 0o700)
	}
	if err == nil || strings.Contains(err.Error(), "Nothing is changed") ||
		!strings.Contains(err.Error(), "could not be put back: ~/"+programPath+", ~/"+recordPath) {
		t.Error(err)
	}
	if _, prompt := bashIn(home); prompt != trialShown {
		t.Error("then the prompt is", prompt)
	}
	if err := update("", nil); err != nil {
		t.Error("again:", err)
	}
	takeAway(t)
	if got := tree(t, home); strings.Count(got, "\n") != 3 {
		t.Error("left:", got)
	}
}

// A program that does not run from its place is found out before anything is changed.
func TestAProgramThatDoesNotRunIsNotInstalled(t *testing.T) {
	home := newHome(t, systemPrompt)
	before := tree(t, home)
	t.Setenv("DOES_NOT_RUN", "1")
	if _, err := setUp(t, nil); err == nil || !strings.Contains(err.Error(), "does not run from ~/.local/bin") {
		t.Error(err)
	}
	if after := tree(t, home); after != before {
		t.Errorf("before\n%s\nafter\n%s", before, after)
	}
}

// The folder in which a program arrives goes when it was left long ago, and stays when it can be in use.
func TestFoldersOfArrival(t *testing.T) {
	home := newHome(t, systemPrompt)
	young, old := filepath.Join(home, arrivalName+"young"), filepath.Join(home, arrivalName+"old")
	for _, folder := range []string{young, old} {
		os.Mkdir(folder, 0o700)
		os.WriteFile(filepath.Join(folder, "mgem-prompt"), []byte("half"), 0o700)
	}
	os.Chtimes(young, time.Time{}, time.Now().Add(-23*time.Hour))
	os.Chtimes(old, time.Time{}, time.Now().Add(-25*time.Hour))
	if _, err := setUp(t, nil); err != nil {
		t.Fatal(err)
	}
	if _, err := os.Stat(filepath.Join(young, "mgem-prompt")); err != nil {
		t.Error("the young one is gone")
	}
	if _, err := os.Stat(old); err == nil {
		t.Error("the old one is there")
	}
}

// A program that was put in its place by hand can be replaced by a newer one, and removed.
func TestAProgramPutThereByHand(t *testing.T) {
	home := newHome(t, systemPrompt)
	before := tree(t, home)
	program := filepath.Join(home, programPath)
	self, _ := os.ReadFile("/proc/self/exe")
	os.MkdirAll(filepath.Dir(program), 0o700)
	os.WriteFile(program, self, 0o755)
	said, err := setUp(t, nil)
	if err != nil {
		t.Fatal(err)
	}
	if !strings.Contains(said, "~/"+programPath+" is there already, and counts as installed") ||
		strings.Contains(said, "~/"+scriptPath+" is there already") {
		t.Error("it is not told:", said)
	}
	if _, ours, _ := readRecord(home).find(home, programPath); !ours {
		t.Error("it is not in the record")
	}
	older(home)
	if _, err := setUp(t, nil); err != nil {
		t.Error("a newer one:", err)
	}
	takeAway(t)
	os.Remove(filepath.Join(home, ".local", "bin"))
	os.Remove(filepath.Join(home, ".local"))
	if after := tree(t, home); after != before {
		t.Errorf("before\n%s\nafter\n%s", before, after)
	}
}

// ends waits a moment for a process to end, and returns whether it has.
func ends(number string) bool {
	for range 40 {
		about, err := os.ReadFile("/proc/" + number + "/stat")
		if err != nil || strings.Contains(string(about), ") Z ") {
			return true
		}
		time.Sleep(50 * time.Millisecond)
	}
	return false
}

// The trial of Bash keeps off the terminal and the history, and takes with it what the files there have started.
func TestTheTrialLeavesNothing(t *testing.T) {
	defer func(was time.Duration) { trialTime = was }(trialTime)
	for what, more := range map[string]string{"that goes well": "", "that hangs": "sleep 60\n"} {
		home := newHome(t, systemPrompt+"HISTFILE=~/.bash_history\nset -o history\nhistory -s one\n"+
			"read -r -a about < /proc/$$/stat\necho $$ ${about[5]} > ~/session\n"+
			"sleep 60 > /dev/null 2>&1 &\necho $! > ~/behind\n"+more)
		trialTime = 10 * time.Second
		if more != "" {
			trialTime = time.Second
		}
		try(context.Background(), findBash(), false, "")
		text, _ := os.ReadFile(filepath.Join(home, "session"))
		if words := strings.Fields(string(text)); len(words) != 2 || words[0] != words[1] {
			t.Errorf("a trial %s: no session of its own: %q", what, text)
		}
		behind, _ := os.ReadFile(filepath.Join(home, "behind"))
		if number := strings.TrimSpace(string(behind)); number == "" || !ends(number) {
			t.Errorf("a trial %s: what it started goes on: %q", what, number)
		}
		if _, err := os.Stat(filepath.Join(home, ".bash_history")); err == nil {
			t.Errorf("a trial %s: the history is written", what)
		}
	}
}

// Settings that came from another computer do not count once MGEM's package is there.
func TestWhenTheSettingsSentCount(t *testing.T) {
	home := newHome(t, systemPrompt)
	os.MkdirAll(filepath.Join(home, filepath.Dir(aloneSettings)), 0o700)
	os.WriteFile(filepath.Join(home, aloneSettings), []byte(`{"promptLines": 1}`), 0o600)
	if loadSettings().lines != 1 {
		t.Error("they do not count without the package")
	}
	packageFile = os.Args[0]
	defer func() { packageFile = "/nonexistent" }()
	if loadSettings().lines != 2 {
		t.Error("they count with the package")
	}
}

// What is damaged behind its back leaves the prompt of the system, and no error.
func TestBashWithoutAProgramThatRuns(t *testing.T) {
	home := newHome(t, systemPrompt)
	program := filepath.Join(home, programPath)
	for what, damage := range map[string]func(){
		"gone":               func() { os.Remove(program) },
		"cut off":            func() { anew(program, func(text []byte) []byte { return text[:5000] }) },
		"empty":              func() { anew(program, func([]byte) []byte { return nil }) },
		"not to be run":      func() { os.Chmod(program, 0o644) },
		"another processor":  func() { anew(program, otherProcessor) },
		"without its folder": func() { os.RemoveAll(filepath.Dir(program)) },
		"without the script": func() { os.Remove(filepath.Join(home, scriptPath)) },
	} {
		if _, err := setUp(t, nil); err != nil {
			t.Fatal(what, err)
		}
		damage()
		if complaints, prompt := bashIn(home); complaints != "" || prompt == trialShown || prompt == "" {
			t.Errorf("%s: %q, and the prompt is %q", what, complaints, prompt)
		}
		os.Remove(program)
		takeAway(t)
	}
}

// anew puts a changed program in the place of the one at path. The system does not always let one that has just run be
// written to.
func anew(path string, change func([]byte) []byte) {
	text, _ := os.ReadFile(path)
	os.Remove(path)
	os.WriteFile(path, change(text), 0o755)
}

// otherProcessor makes a program one for a processor that nothing here emulates.
func otherProcessor(text []byte) []byte {
	const machine, sparc = 18, 43
	text[machine] = sparc
	return text
}
