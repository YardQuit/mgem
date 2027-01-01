// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"context"
	_ "embed"
	"errors"
	"fmt"
	"io/fs"
	"os"
	"os/exec"
	"path/filepath"
	"slices"
	"strings"
	"syscall"
	"time"

	"mgem/helpers/internal/whole"
)

// bashFile is what Bash reads, the same as the package installs for every account.
//
//go:embed mgem-prompt.sh
var bashFile []byte

// Where things are in the home folder. mgem-prompt.sh finds the program from where it is itself.
const (
	programPath = ".local/bin/mgem-prompt"
	scriptPath  = ".local/share/mgem/mgem-prompt.sh"
	recordPath  = ".local/share/mgem/prompt-installed"
)

// installed are the files that "install" puts there and folders the ones that they are in, outer ones first.
var (
	installed = []string{programPath, scriptPath, aloneSettings}
	folders   = []string{".local", ".local/bin", ".local/share", ".local/share/mgem", ".config", ".config/mgem"}
)

// A test sets others.
var (
	// packageFile is there when the package has set up the prompt for every account.
	packageFile = "/etc/profile.d/zz-mgem-prompt.sh"
	isRoot      = func() bool { return os.Getuid() == 0 }
	// beforeStep is called before each change to the home folder.
	beforeStep = func(string) {}
)

// piece is a file that is to be in the home folder.
type piece struct {
	path string
	data []byte
	mode fs.FileMode
}

// setup is the work on one home folder.
type setup struct {
	talker
	home string
	rc   *bashrc
	had  *record
	// same are files that are there already as they are to be, and that "install" did not put there.
	same []string
}

// begin finds the home folder and what is installed there, and locks it until what it returns is called.
func begin(t talker) (*setup, func(), error) {
	if isRoot() {
		return nil, nil, errors.New("root's shell keeps the system's prompt; do this with the account that is to have MGEM's")
	}
	home, err := homeFolder()
	if err != nil {
		return nil, nil, err
	}
	rc, err := findBashrc(home)
	if err != nil {
		return nil, nil, err
	}
	unlock, err := lockHome(home)
	if err != nil {
		return nil, nil, plain(err)
	}
	return &setup{talker: t, home: home, rc: rc, had: readRecord(home)}, unlock, nil
}

// install sets the prompt up for this account, after showing what it changes and asking. What is there of an older
// version is replaced. The settings are for a computer without MGEM, and nil leaves those that are there.
func install(stopping context.Context, t talker, settings []byte) (err error) {
	defer func() { err = unchanged(err) }()
	if _, err := os.Stat(packageFile); err == nil {
		t.say("MGEM's prompt is on this computer already, for every account. Nothing is changed.")
		return nil
	}
	s, unlock, err := begin(t)
	if err != nil {
		return err
	}
	defer unlock()
	bash := findBash()
	if err := newEnough(stopping, bash); err != nil {
		return err
	}
	if err := s.rc.ready(accountLine); err != nil {
		return err
	}
	pieces, err := s.missing(settings)
	if err != nil {
		return err
	}
	rcText, _, err := s.rc.read()
	if err != nil {
		return err
	}
	line := !accountLine.in(rcText)
	if len(pieces) == 0 && !line {
		// One that was killed at its very end has left copies.
		s.sweep()
		t.say("This version of the prompt is installed already. Nothing is changed.")
		return nil
	}
	s.show(pieces, line)
	own := tryBefore(stopping, bash) == trialOwn
	if own {
		t.say("This account has a prompt of its own, which stays. MGEM's comes once that is gone.")
	}
	shell := os.Getenv("SHELL")
	otherShell := shell != "" && filepath.Base(shell) != "bash"
	if otherShell {
		t.say("The login shell of this account is " + shell + ". The prompt comes only in a Bash that is started there.")
	}
	yes, err := t.ask(stopping)
	if err == nil {
		err = context.Cause(stopping)
	}
	if err != nil {
		return err
	}
	if !yes {
		t.say("Nothing is changed.")
		return nil
	}
	if err := s.place(stopping, pieces, line); err != nil {
		return err
	}
	s.tellResult(stopping, bash, own, otherShell)
	return nil
}

// missing returns the files that are not there as they are to be. One that "install" did not put there, or that was
// changed since, stays: without the program or the file for Bash there is no prompt, and settings can be of one's own.
func (s *setup) missing(settings []byte) ([]piece, error) {
	program, err := os.ReadFile("/proc/self/exe")
	if err != nil {
		return nil, err
	}
	var pieces []piece
	for _, p := range []piece{
		{programPath, program, 0o755},
		{scriptPath, bashFile, 0o644},
		{aloneSettings, settings, 0o644},
	} {
		if p.data == nil {
			continue
		}
		if p.path == aloneSettings {
			if _, err := os.Stat(fullSettings()); err == nil {
				s.say("The prompt goes by the settings of MGEM that are in " + fullSettings() + ".")
				continue
			}
		}
		sum, ours, there := s.had.find(s.home, p.path)
		switch {
		case there && sum == sumOf(p.data):
			if !ours {
				// Put there by hand, as the program can be. It counts as installed, so that a newer one can replace it.
				s.had.files[p.path] = []string{sum}
				s.same = append(s.same, p.path)
			}
		case there && !ours && p.path == aloneSettings:
			s.say("~/" + p.path + " was changed by hand and stays.")
		case there && !ours:
			return nil, fmt.Errorf("~/%s is there and is not what this program has installed; "+
				"move it away and try again", p.path)
		default:
			pieces = append(pieces, p)
		}
	}
	return pieces, nil
}

// show tells what is to be changed.
func (s *setup) show(pieces []piece, line bool) {
	if len(pieces) > 0 {
		s.say("MGEM's prompt for Bash, for this account alone. These files are written:")
		for _, p := range pieces {
			what := ""
			if _, _, there := s.had.find(s.home, p.path); there {
				what = " (replaced)"
			}
			s.item("~/" + p.path + what)
		}
	}
	for _, path := range s.same {
		s.say("~/" + path + " is there already, and counts as installed from then on: \"remove\" takes it away too.")
	}
	if line {
		s.say("This line is put at the end of " + s.rc.shown + ":")
		s.item(string(accountLine))
	}
}

// place writes the files and the line. Whatever goes wrong before the end is taken back, and whenever it is cut off,
// Bash starts as it did: the line does nothing without the file that it names, and that nothing without the program.
func (s *setup) place(stopping context.Context, pieces []piece, line bool) (err error) {
	c := &change{home: s.home, stopping: stopping}
	defer func() { err = c.end(err) }()
	now := &record{files: map[string][]string{}, made: slices.Clone(s.had.made)}
	for _, path := range installed {
		if sum, ours, _ := s.had.find(s.home, path); ours {
			now.files[path] = []string{sum}
		}
	}
	for _, folder := range folders {
		full := filepath.Join(s.home, folder)
		if !slices.ContainsFunc(pieces, func(p piece) bool { return strings.HasPrefix(p.path, folder+"/") }) &&
			!strings.HasPrefix(recordPath, folder+"/") {
			continue
		}
		if err := os.Mkdir(full, 0o700); err == nil {
			c.done("", func() error { return os.Remove(full) })
			now.made = append(now.made, folder)
		} else if !errors.Is(err, fs.ErrExist) {
			return err
		}
	}
	s.sweep()
	if _, err := os.Lstat(s.rc.path); errors.Is(err, fs.ErrNotExist) {
		now.made = append(now.made, ".bashrc")
	}

	// All are on the disk before the first takes its place, so a full disk is found out here.
	var files []*readied
	for _, p := range pieces {
		file, err := c.ready(p)
		if err != nil {
			return err
		}
		if p.path == programPath {
			if err := runs(stopping, file.part.At); err != nil {
				return err
			}
		}
		files = append(files, file)
		now.files[p.path] = append(now.files[p.path], sumOf(p.data))
	}
	noted, err := c.ready(piece{recordPath, now.text(), 0o644})
	if err != nil {
		return err
	}
	if err := context.Cause(stopping); err != nil {
		return err
	}
	// From here on it goes to the end, which takes no time.
	if err := noted.place(); err != nil {
		return err
	}
	if line {
		beforeStep("line")
		if err := s.rc.add(accountLine); err != nil {
			return err
		}
		c.done(s.rc.shown, func() error { return s.takeLine(now) })
	}
	for _, file := range files {
		if err := file.place(); err != nil {
			return err
		}
	}
	return nil
}

// runs returns why the program cannot be run from where it is to be, or nil.
func runs(stopping context.Context, path string) error {
	limited, cancel := context.WithTimeout(stopping, 5*time.Second)
	defer cancel()
	err := exec.CommandContext(limited, path, "preview").Run()
	switch {
	case context.Cause(stopping) != nil:
		return context.Cause(stopping)
	case errors.Is(err, fs.ErrPermission):
		return errors.New("no program can be run from ~/.local/bin; the disk may be mounted with noexec")
	case err != nil:
		return errors.New("the program does not run from ~/.local/bin: " + err.Error())
	}
	return nil
}

// unchanged adds to an error that there was none but that, unless it says otherwise.
func unchanged(err error) error {
	var half *halfDone
	if err == nil || errors.As(err, &half) {
		return err
	}
	return fmt.Errorf("%w. Nothing is changed", err)
}

// plain says in words what an error of the system means for the person.
func plain(err error) error {
	switch {
	case errors.Is(err, syscall.ENOSPC), errors.Is(err, syscall.EDQUOT):
		return errors.New("there is no room left on the disk of the home folder")
	case errors.Is(err, fs.ErrPermission), errors.Is(err, syscall.EROFS):
		return fmt.Errorf("the home folder cannot be written in: %w", err)
	}
	return err
}

// tellResult says how it went, by a trial of Bash as it starts from now on.
func (s *setup) tellResult(stopping context.Context, bash string, own, otherShell bool) {
	found := try(stopping, bash, !otherShell, "")
	if found == trialAbsent && !otherShell && try(stopping, bash, false, "") != trialAbsent {
		s.say("The prompt is installed for new terminals. A login, as over SSH, does not read " + s.rc.shown +
			" here. It does with this line in ~/" + s.loginFile() + ":")
		s.item(". ~/.bashrc")
		return
	}
	switch {
	case own || found == trialOwn:
		s.say("The prompt is installed. The account's own prompt stays, and MGEM's comes once that is gone.")
	case found == trialShown:
		s.say("The prompt is installed. Each new Bash has it.")
	case found == trialSilent && !loadSettings().on:
		s.say("The prompt is installed, and switched off by the settings.")
	case found == trialAbsent:
		s.say("The prompt is installed, and does not come: " + s.rc.shown + " ends before its last line is read.")
	default:
		s.say("The prompt is installed. A trial of Bash did not show whether it comes.")
	}
}

// loginFile returns the file that a login shell reads in the home folder, or would.
func (s *setup) loginFile() string {
	for _, name := range []string{".bash_profile", ".bash_login", ".profile"} {
		if _, err := os.Stat(filepath.Join(s.home, name)); err == nil {
			return name
		}
	}
	return ".bash_profile"
}

// remove takes away what "install" has put there. A file that was changed since stays and is named.
func remove(t talker) error {
	s, unlock, err := begin(t)
	if err != nil {
		return err
	}
	defer unlock()
	text, _, err := s.rc.read()
	if err != nil {
		return err
	}
	line := accountLine.takenFrom(text) != text
	if line {
		// First, so that nothing is loaded while the rest goes, and nothing has gone when it cannot be done.
		beforeStep("line")
		if err := s.takeLine(s.had); err != nil {
			return err
		}
	}
	var gone, stays []string
	for _, path := range []string{scriptPath, aloneSettings, programPath} {
		_, ours, there := s.had.find(s.home, path)
		switch {
		case ours:
			beforeStep("remove " + path)
			if err := os.Remove(filepath.Join(s.home, path)); err != nil {
				return err
			}
			gone = append(gone, path)
		case there:
			stays = append(stays, path)
		}
	}
	beforeStep("remove " + recordPath)
	s.sweep()
	os.Remove(filepath.Join(s.home, recordPath))
	for _, folder := range slices.Backward(folders) {
		// One with something in it stays.
		if slices.Contains(s.had.made, folder) {
			os.Remove(filepath.Join(s.home, folder))
		}
	}

	if line || len(gone) > 0 {
		s.say("MGEM's prompt is taken away. A Bash that is open has the system's at its next Enter.")
	} else {
		s.say("MGEM's prompt is not installed for this account.")
	}
	for _, path := range gone {
		s.item("~/" + path + " (removed)")
	}
	if line {
		s.item("the line in " + s.rc.shown + " (removed)")
	}
	for _, path := range stays {
		s.item("~/" + path + " stays: install did not put it there, or it was changed since")
	}
	if accountLine.in(accountLine.takenFrom(text)) {
		s.item("a line in " + s.rc.shown + " stays: it was changed since")
	}
	return nil
}

// takeLine takes the line out of ~/.bashrc, and the file too when it was made for the line and has nothing else.
func (s *setup) takeLine(known *record) error {
	if err := s.rc.take(accountLine); err != nil {
		return err
	}
	if text, _, err := s.rc.read(); err == nil && text == "" && slices.Contains(known.made, ".bashrc") {
		os.Remove(s.rc.path)
	}
	return nil
}

// sweep removes what an earlier one has left that was killed half way: files beside their places, and the folders in
// which a program arrives from another computer.
func (s *setup) sweep() {
	sweepBeside(s.rc.path)
	for _, path := range append([]string{recordPath}, installed...) {
		sweepBeside(filepath.Join(s.home, path))
	}
	left, _ := filepath.Glob(filepath.Join(globbed(s.home), arrivalName+"*"))
	for _, folder := range left {
		// A younger one can be in use.
		if info, err := os.Lstat(folder); err == nil && info.IsDir() && time.Since(info.ModTime()) > 24*time.Hour {
			os.Remove(filepath.Join(folder, "mgem-prompt"))
			os.Remove(folder)
		}
	}
}

// sweepBeside removes what one that was killed has left while it wrote the file at path.
func sweepBeside(path string) {
	before, after := whole.Parts(path)
	left, _ := filepath.Glob(filepath.Join(globbed(filepath.Dir(path)), globbed(before)+"*"+after))
	for _, part := range left {
		os.Remove(part)
	}
}

// globbed returns a path as a pattern that stands for it alone.
func globbed(path string) string {
	return strings.NewReplacer(`\`, `\\`, "*", `\*`, "?", `\?`, "[", `\[`).Replace(path)
}
