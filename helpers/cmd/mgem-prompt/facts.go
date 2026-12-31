// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"context"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"slices"
	"strings"
	"syscall"
	"time"
)

// facts are what a prompt tells.
type facts struct {
	status    int
	took      time.Duration
	sudo      bool
	sudoUntil int64 // in seconds since 1970
	remote    string
	container string // the name of it
	kind      string // "toolbox", "distrobox" or "container"
	folder    string
	readOnly  bool
	repo      *repository
}

// How long sudo remembers a password unless sudoers says otherwise, and how long it may take to answer.
const (
	sudoRemembers = 5 * time.Minute
	sudoTime      = time.Second
)

// The files that tell of a container are looked for here. A test sets another.
var runFolder = "/run"

// gather finds what there is to tell here. The settings say what is not asked for.
func gather(s settings, history string, until int64, now time.Time) facts {
	f := facts{sudoUntil: until}
	name, kind := containerHere()
	if s.container {
		f.container, f.kind = name, kind
	}
	// A container has sudo without a password, which says nothing there.
	if s.sudo && kind == "" {
		f.sudoUntil = askSudo(history, until, now)
		f.sudo = now.Unix() < f.sudoUntil
	}
	if s.remote && os.Getenv("SSH_CONNECTION")+os.Getenv("SSH_TTY") != "" {
		f.remote = hostName()
	}
	cwd := os.Getenv("PWD")
	if !filepath.IsAbs(cwd) {
		cwd, _ = os.Getwd()
	}
	f.readOnly = syscall.Access(cwd, 2 /* W_OK */) != nil
	// Where the folder really is, which is where git looks from.
	physical, err := filepath.EvalSymlinks(cwd)
	top := ""
	if err == nil {
		top = findRepository(physical)
	}
	if top != "" && s.git {
		f.repo = readRepository(top, s.counts)
	}
	f.folder = shownFolder(cwd, physical, top, os.Getenv("HOME"), s.folders)
	return f
}

// madeUp returns facts to show what the settings do.
func madeUp(s settings) facts {
	// Short enough to stand in one line each in the Control Panel.
	f := facts{folder: "~/garden"}
	if s.sudo {
		f.sudo = true
	}
	if s.remote {
		f.remote = "nas"
	}
	if s.container {
		f.container, f.kind = "dev", "toolbox"
	}
	if s.git {
		f.repo = &repository{branch: "main"}
		if s.counts {
			f.repo.counted, f.repo.modified, f.repo.staged, f.repo.untracked, f.repo.ahead = true, 2, 1, 1, 1
		}
	}
	f.took = 12 * time.Second
	return f
}

// hostName returns the name of the computer up to its first dot.
func hostName() string {
	name, _ := os.Hostname()
	name, _, _ = strings.Cut(name, ".")
	return name
}

// containerHere returns the name and kind of the container that this runs in, both empty outside one.
func containerHere() (name, kind string) {
	text, err := readSmall(filepath.Join(runFolder, ".containerenv"), 1<<16)
	_, toolbox := os.Stat(filepath.Join(runFolder, ".toolboxenv"))
	switch {
	case toolbox == nil:
		kind = "toolbox"
	case os.IsNotExist(err):
		return "", ""
	case os.Getenv("DISTROBOX_ENTER_PATH") != "" || os.Getenv("CONTAINER_ID") != "":
		kind = "distrobox"
	default:
		kind = "container"
	}
	// Podman fills the file only for some containers.
	for _, line := range strings.Split(string(text), "\n") {
		if value, ok := strings.CutPrefix(line, "name="); ok {
			name = strings.Trim(value, `"`)
		}
	}
	if name == "" {
		name = hostName()
	}
	return name, kind
}

// A command line that has sudo in it, and one that only tells sudo to forget.
var (
	withSudo   = regexp.MustCompile(`(^|[^[:alnum:]_/.-])sudo($|[^[:alnum:]_.-])`)
	forgetSudo = regexp.MustCompile(`^\s*[0-9]*\*?\s*sudo\s+(-k|-K|--reset-timestamp|--remove-timestamp)\s*$`)
)

// askSudo returns until when sudo is taken to work without a password. It is asked only after a command with sudo
// in it, in a way that neither asks for a password nor makes sudo remember one for longer.
func askSudo(history string, until int64, now time.Time) int64 {
	switch {
	case forgetSudo.MatchString(history):
		return 0
	case !withSudo.MatchString(history):
		return until
	}
	ctx, cancel := context.WithTimeout(context.Background(), sudoTime)
	defer cancel()
	// A path that PATH has relative to the folder is not found, so a folder cannot bring its own sudo.
	path, err := exec.LookPath("sudo")
	if err != nil {
		return 0
	}
	command := exec.CommandContext(ctx, path, "-n", "-N", "true")
	command.WaitDelay = 100 * time.Millisecond
	if command.Run() != nil {
		return 0
	}
	return now.Add(sudoRemembers).Unix()
}

// shownFolder returns the path to show: under the home as "~", in a repository from the top of it, and of no more
// than so many folders.
func shownFolder(cwd, physical, top, home string, folders int) string {
	under := func(path, folder string) (string, bool) {
		rest, ok := strings.CutPrefix(path, folder)
		return rest, ok && folder != "" && folder != "/" && (rest == "" || rest[0] == '/')
	}
	shown, start := cwd, ""
	if rest, ok := under(cwd, home); ok {
		shown = "~" + rest
	}
	if rest, ok := under(physical, top); ok && top != home && strings.Count(top, "/") > 1 {
		shown, start = filepath.Base(top)+rest, "…/"
	}
	parts := strings.Split(strings.TrimRight(shown, "/"), "/")
	// "~" or the empty part before the first "/" is not counted.
	most := folders
	if start == "" {
		most++
	}
	if len(parts) > most {
		parts, start = slices.Clone(parts[len(parts)-folders:]), "…/"
	}
	if shown = strings.Join(parts, "/"); shown == "" {
		shown = "/"
	}
	return start + shown
}
