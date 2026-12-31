// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"context"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"slices"
	"strconv"
	"strings"
	"syscall"
	"time"
)

// facts are what a prompt tells.
type facts struct {
	status    int
	took      time.Duration
	sudo      bool
	remote    string
	container string // the name of it
	kind      string // "toolbox", "distrobox" or "container"
	folder    string
	readOnly  bool
	repo      *repository
}

// carried is what one prompt hands on to the next, through Bash.
type carried struct {
	sudoAsked int64 // when sudo last said yes, in seconds since 1970, or 0 where the tag for it is not shown
	// A folder that did not answer in time, and until when it is left alone, in seconds since 1970.
	dead      string
	deadUntil int64
}

// parseCarried reads what String wrote. Anything else says nothing.
func parseCarried(text string) carried {
	var s carried
	asked, rest, _ := strings.Cut(text, " ")
	s.sudoAsked, _ = strconv.ParseInt(asked, 10, 64)
	until, folder, _ := strings.Cut(rest, " ")
	if named, err := strconv.Unquote(folder); err == nil {
		s.dead = named
		s.deadUntil, _ = strconv.ParseInt(until, 10, 64)
	}
	return s
}

// String writes it as one line.
func (s carried) String() string {
	asked := strconv.FormatInt(s.sudoAsked, 10)
	if s.dead == "" {
		return asked
	}
	return asked + " " + strconv.FormatInt(s.deadUntil, 10) + " " + strconv.Quote(s.dead)
}

// within returns what f finds, or false when it has not found it in time. f is then left to itself.
func within[T any](limit time.Duration, f func() T) (T, bool) {
	found := make(chan T, 1)
	go func() { found <- f() }()
	select {
	case v := <-found:
		return v, true
	case <-time.After(limit):
		var none T
		return none, false
	}
}

// How long sudo may take to answer, and for how long a yes is believed. Each question leaves a record in the
// system's audit, so it is not put at every prompt.
const (
	sudoTime  = time.Second
	sudoHolds = time.Minute
)

// How long the whole program may take, how long what is read from disks may, and for how long a folder that did
// not answer is not looked into again.
const (
	wholeTime = 2 * time.Second
	diskTime  = 1500 * time.Millisecond
	deadFor   = 30 * time.Second
)

// The files that tell of a container are looked for here. A test sets another.
var runFolder = "/run"

// gather finds what there is to tell here. The settings say what is not asked for. What is read from disks has
// diskTime, and what it has not told by then is left out.
func gather(s settings, history string, was *carried) facts {
	f := facts{}
	name, kind := containerHere()
	if s.container {
		f.container, f.kind = name, kind
	}
	// A container has sudo without a password, which says nothing there. Sudo is asked while the disk is looked at,
	// so that neither takes the other's time.
	answer := make(chan int64, 1)
	if s.sudo && kind == "" {
		asked := was.sudoAsked
		go func() { answer <- sudoOpen(history, asked, time.Now().Unix()) }()
	} else {
		answer <- 0
	}
	lookAtFolder(&f, s, was)
	asked := <-answer
	f.sudo = asked != 0
	if s.sudo && kind == "" {
		was.sudoAsked = asked
	}
	if s.remote && os.Getenv("SSH_CONNECTION")+os.Getenv("SSH_TTY") != "" {
		f.remote = hostName()
	}
	return f
}

// lookAtFolder fills in what there is to tell of the folder.
func lookAtFolder(f *facts, s settings, was *carried) {
	cwd := os.Getenv("PWD")
	if !filepath.IsAbs(cwd) {
		cwd, _ = os.Getwd()
	}
	now, home := time.Now(), os.Getenv("HOME")
	left := was.dead != "" && now.Unix() < was.deadUntil &&
		(cwd == was.dead || strings.HasPrefix(cwd, was.dead+"/"))
	if !left {
		was.dead = ""
		if found, ok := within(diskTime, func() sight { return look(s, cwd, home) }); ok {
			f.folder, f.readOnly, f.repo = found.folder, found.readOnly, found.repo
			return
		}
		was.dead, was.deadUntil = cwd, now.Add(deadFor).Unix()
	}
	// Without a look at the disk the path is all there is.
	f.folder = shownFolder(cwd, cwd, "", home, s.folders)
}

// sight is what is seen of a folder.
type sight struct {
	folder   string
	readOnly bool
	repo     *repository
}

// look reads what there is of a folder. Where the disk does not answer it may never return.
func look(s settings, cwd, home string) sight {
	var found sight
	found.readOnly = syscall.Access(cwd, 2 /* W_OK */) != nil
	// Where the folder really is, which is where git looks from.
	physical, err := filepath.EvalSymlinks(cwd)
	top := ""
	if err == nil {
		top = findRepository(physical)
	}
	if top != "" && s.git {
		found.repo = readRepository(top, s.counts)
	}
	found.folder = shownFolder(cwd, physical, top, home, s.folders)
	return found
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

// sudoOpen returns when sudo last said that it works without a password, or 0 when it does not. It is asked after a
// command with sudo in it, and then once a minute for as long as it says yes, so that the tag goes when sudo forgets.
// history is the last command, with "?" before it where that can be an older one; then sudo is asked also about one
// that tells it to forget. asked is what this returned for the prompt before, and now the time.
func sudoOpen(history string, asked, now int64) int64 {
	switch {
	case forgetSudo.MatchString(history):
		return 0
	case withSudo.MatchString(history):
	case asked == 0:
		return 0
	case now >= asked && now-asked < int64(sudoHolds/time.Second):
		return asked
	}
	if askSudo() {
		return now
	}
	return 0
}

// askSudo tells whether sudo works without a password. Asking runs no command, asks for no password and does not
// make sudo remember one for longer; only a no is written to sudo's log.
func askSudo() bool {
	ctx, cancel := context.WithTimeout(context.Background(), sudoTime)
	defer cancel()
	// A path that PATH has relative to the folder is not found, so a folder cannot bring its own sudo.
	path, err := exec.LookPath("sudo")
	if err != nil {
		return false
	}
	command := exec.CommandContext(ctx, path, "-n", "-N", "-v")
	command.WaitDelay = 100 * time.Millisecond
	return command.Run() == nil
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
