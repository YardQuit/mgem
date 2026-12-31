// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"bufio"
	"context"
	"io"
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

// repository is what a prompt tells of one.
type repository struct {
	branch   string // empty when detached
	commit   string
	upstream string
	state    string // such as "MERGING", or empty
	// Whether git counted, and whether it was too slow to.
	counted, late bool

	conflicted, deleted, renamed, modified, staged, untracked, ahead, behind, stashed int
}

// How long git may take.
var gitTime = 600 * time.Millisecond

// The git that is run: the system's, and not one that PATH finds, which may be a script that reads what a
// repository says. A test sets another.
var gitPath = "/usr/bin/git"

// deviceOf returns the number of the file system that a folder is on, or zero. A test sets another.
var deviceOf = func(folder string) uint64 {
	var found syscall.Stat_t
	if syscall.Stat(folder, &found) != nil {
		return 0
	}
	return uint64(found.Dev)
}

// findRepository returns the folder at or above this one that has a ".git", or an empty text. Like git it stops
// at another file system and below the folders of GIT_CEILING_DIRECTORIES. It does not look above the home either:
// where homes are mounted as they are asked for, that asks for a person called ".git".
func findRepository(folder string) string {
	real := func(path string) string {
		if found, err := filepath.EvalSymlinks(path); err == nil {
			return found
		}
		return filepath.Clean(path)
	}
	home := ""
	if given := os.Getenv("HOME"); filepath.IsAbs(given) {
		home = real(given)
	}
	ceilings := map[string]bool{}
	for _, given := range filepath.SplitList(os.Getenv("GIT_CEILING_DIRECTORIES")) {
		if filepath.IsAbs(given) {
			ceilings[real(given)] = true
		}
	}
	across := slices.Contains([]string{"1", "true", "yes", "on"},
		strings.ToLower(os.Getenv("GIT_DISCOVERY_ACROSS_FILESYSTEM")))
	for {
		if _, err := os.Lstat(filepath.Join(folder, ".git")); err == nil {
			return folder
		}
		above := filepath.Dir(folder)
		if above == folder || folder == home || ceilings[above] || !across && deviceOf(above) != deviceOf(folder) {
			return ""
		}
		folder = above
	}
}

// gitFolder returns where git keeps what it knows of the repository with this top: ".git" or, when that is a file,
// the folder that it names. It returns an empty text when there is neither.
func gitFolder(top string) string {
	dot := filepath.Join(top, ".git")
	if info, err := os.Stat(dot); err == nil && info.IsDir() {
		return dot
	}
	text, err := readSmall(dot, 1<<13)
	if err != nil {
		return ""
	}
	named, ok := strings.CutPrefix(strings.TrimRight(string(text), "\r\n"), "gitdir: ")
	if !ok {
		return ""
	}
	if !filepath.IsAbs(named) {
		named = filepath.Join(top, named)
	}
	if info, err := os.Stat(named); err != nil || !info.IsDir() {
		return ""
	}
	return named
}

var objectName = regexp.MustCompile(`^[0-9a-f]{40,64}$`)

// firstLine returns the first line of a small file, or an empty text.
func firstLine(path string) string {
	text, err := readSmall(path, 1<<13)
	if err != nil {
		return ""
	}
	line, _, _ := strings.Cut(string(text), "\n")
	return line
}

// readRepository tells of the repository with this top, or returns nil when it is none. Without counts git is
// not run.
func readRepository(top string, counts bool) *repository {
	folder := gitFolder(top)
	if folder == "" {
		return nil
	}
	r := &repository{}
	if counts {
		r.count(top)
	}
	if r.branch == "" && r.commit == "" {
		head := firstLine(filepath.Join(folder, "HEAD"))
		if branch, ok := strings.CutPrefix(head, "ref: refs/heads/"); ok {
			r.branch = branch
		} else if objectName.MatchString(head) {
			r.commit = head
		} else {
			return nil
		}
	}
	r.state = state(folder)
	return r
}

// state returns what git is in the middle of.
func state(folder string) string {
	there := func(name string) bool {
		_, err := os.Stat(filepath.Join(folder, name))
		return err == nil
	}
	step := func(at, of string) string {
		number := func(name string) string {
			line := firstLine(filepath.Join(folder, name))
			if _, err := strconv.Atoi(line); err != nil {
				return ""
			}
			return line
		}
		if at, of = number(at), number(of); at != "" && of != "" {
			return " " + at + " of " + of
		}
		return ""
	}
	switch {
	case there("rebase-merge"):
		return "REBASING" + step("rebase-merge/msgnum", "rebase-merge/end")
	case there("rebase-apply"):
		return "REBASING" + step("rebase-apply/next", "rebase-apply/last")
	case there("MERGE_HEAD"):
		return "MERGING"
	case there("CHERRY_PICK_HEAD"):
		return "PICKING"
	case there("REVERT_HEAD"):
		return "REVERTING"
	case there("BISECT_LOG"):
		return "BISECTING"
	}
	return ""
}

// What makes git run a program or write while it looks at a repository, put out of the way. A repository's own
// settings can name such programs, and a folder is entered before it is trusted. Where the kernel has Landlock, git
// cannot start any other program in the first place.
var harmless = []string{
	"-c", "core.fsmonitor=false", "-c", "core.hooksPath=/dev/null", "-c", "status.submoduleSummary=false",
	"-c", "safe.bareRepository=explicit",
}

// count asks git, which has gitTime for it. Where git would not heed what is put out of the way, it is not asked.
func (r *repository) count(top string) {
	path, err := exec.LookPath(gitPath)
	if err != nil {
		return
	}
	ctx, cancel := context.WithTimeout(context.Background(), gitTime)
	defer cancel()
	// The thread that starts git stays until it ends, so that git is ended when this program is.
	confined(path, func() { r.ask(ctx, path, top) })
	r.late = ctx.Err() != nil
}

// ask runs git twice: for what the settings say of filters, and then for the counts.
func (r *repository) ask(ctx context.Context, path, top string) {
	// Git does not look above the top for another repository.
	environment := append(gitEnvironment(), "GIT_CEILING_DIRECTORIES="+filepath.Dir(top))
	overrides, ok := filterOverrides(ctx, path, top, environment)
	if !ok {
		return
	}
	arguments := append(slices.Clone(harmless), "status", "--porcelain=v2", "--branch", "--show-stash",
		"--ignore-submodules=all", "--untracked-files=normal")
	command := gitCommand(ctx, path, top, withSettings(environment, overrides), arguments)
	out, err := command.StdoutPipe()
	if err != nil || command.Start() != nil {
		return
	}
	r.parse(out)
	r.counted = command.Wait() == nil && ctx.Err() == nil
}

// gitCommand prepares git in the top of a repository. When the context ends, it is killed with all that it started.
func gitCommand(ctx context.Context, path, top string, environment, arguments []string) *exec.Cmd {
	command := exec.CommandContext(ctx, path, arguments...)
	command.Dir, command.Env = top, environment
	command.SysProcAttr = &syscall.SysProcAttr{Setpgid: true, Pdeathsig: syscall.SIGKILL}
	command.Cancel = func() error { return syscall.Kill(-command.Process.Pid, syscall.SIGKILL) }
	command.WaitDelay = 100 * time.Millisecond
	return command
}

// gitEnvironment is the environment without what would point git to another repository or its loader to other
// libraries, and with what keeps it from writing, asking or fetching.
func gitEnvironment() []string {
	environment := slices.DeleteFunc(os.Environ(), func(entry string) bool {
		name, _, _ := strings.Cut(entry, "=")
		// An empty part of LD_LIBRARY_PATH is the current folder, which for git is the repository.
		return strings.HasPrefix(name, "LD_") || slices.Contains([]string{"GIT_DIR", "GIT_WORK_TREE",
			"GIT_COMMON_DIR", "GIT_INDEX_FILE", "GIT_OBJECT_DIRECTORY", "GIT_NAMESPACE", "GIT_CONFIG_PARAMETERS",
			"GIT_CEILING_DIRECTORIES", "PWD"}, name)
	})
	// A clone that has only a part of its objects would fetch the rest, by a command that its settings name.
	return append(environment, "GIT_OPTIONAL_LOCKS=0", "GIT_NO_LAZY_FETCH=1", "GIT_ALLOW_PROTOCOL=",
		"GIT_TERMINAL_PROMPT=0")
}

// setting is one of git's, as it is given in the environment, where a name may have any character.
type setting struct{ name, value string }

// withSettings adds settings that go before those of every file.
func withSettings(environment []string, settings []setting) []string {
	count := 0
	for _, entry := range environment {
		if value, ok := strings.CutPrefix(entry, "GIT_CONFIG_COUNT="); ok {
			count, _ = strconv.Atoi(value)
		}
	}
	found := slices.DeleteFunc(slices.Clone(environment), func(entry string) bool {
		return strings.HasPrefix(entry, "GIT_CONFIG_COUNT=")
	})
	for i, s := range settings {
		at := strconv.Itoa(count + i)
		found = append(found, "GIT_CONFIG_KEY_"+at+"="+s.name, "GIT_CONFIG_VALUE_"+at+"="+s.value)
	}
	return append(found, "GIT_CONFIG_COUNT="+strconv.Itoa(count+len(settings)))
}

// A setting that is given only to see that git reads the settings in the environment, which it does from 2.31.
var probe = setting{"mgem.probe", "read"}

// filterOverrides returns the settings that switch every filter off, whoever has set it up: a filter is a program
// that git runs to compare a file, and one that the person trusts, such as git-lfs, reads the repository's settings
// and runs what they name. It reports false when the filters cannot be told, or git would not heed this.
func filterOverrides(ctx context.Context, path, top string, environment []string) ([]setting, bool) {
	arguments := append(slices.Clone(harmless), "config", "--null", "--name-only", "--get-regexp", `^(filter|mgem)\.`)
	command := gitCommand(ctx, path, top, withSettings(environment, []setting{probe}), arguments)
	out, err := command.StdoutPipe()
	if err != nil || command.Start() != nil {
		return nil, false
	}
	text, readErr := io.ReadAll(io.LimitReader(out, maxInput+1))
	if len(text) > maxInput {
		command.Cancel()
		command.Wait()
		return nil, false
	}
	if command.Wait() != nil || readErr != nil {
		return nil, false
	}
	return overrides(text)
}

// overrides reads what "git config --null --name-only" prints, and undoes each filter that it names.
func overrides(text []byte) ([]setting, bool) {
	var found []setting
	heeded := false
	for _, name := range strings.Split(string(text), "\x00") {
		if name == probe.name {
			heeded = true
			continue
		}
		rest, ok := strings.CutPrefix(name, "filter.")
		// The name of a filter may have dots in it.
		at := strings.LastIndexByte(rest, '.')
		if !ok || at < 0 {
			continue
		}
		var value string
		switch rest[at+1:] {
		case "clean", "smudge", "process":
		case "required":
			value = "false"
		default:
			continue
		}
		if s := (setting{name, value}); !slices.Contains(found, s) {
			found = append(found, s)
		}
	}
	return found, heeded
}

// parse reads what "git status --porcelain=v2 --branch" prints, a line at a time and however much of it comes.
func (r *repository) parse(out io.Reader) {
	in := bufio.NewReaderSize(out, 1<<16)
	for {
		text, long, err := in.ReadLine()
		if len(text) > 0 {
			r.take(string(text))
		}
		for long && err == nil {
			_, long, err = in.ReadLine()
		}
		if err != nil {
			return
		}
	}
}

// take counts one line of what git prints.
func (r *repository) take(line string) {
	if header, ok := strings.CutPrefix(line, "# "); ok {
		name, value, _ := strings.Cut(header, " ")
		switch name {
		case "branch.oid":
			if objectName.MatchString(value) {
				r.commit = value
			}
		case "branch.head":
			if value != "(detached)" {
				r.branch = value
			}
		case "branch.upstream":
			r.upstream = value
		case "branch.ab":
			ahead, behind, _ := strings.Cut(value, " ")
			r.ahead, _ = strconv.Atoi(strings.TrimPrefix(ahead, "+"))
			r.behind, _ = strconv.Atoi(strings.TrimPrefix(behind, "-"))
		case "stash":
			r.stashed, _ = strconv.Atoi(value)
		}
		return
	}
	switch {
	case strings.HasPrefix(line, "u "):
		r.conflicted++
	case strings.HasPrefix(line, "? "):
		r.untracked++
	case len(line) > 3 && (line[0] == '1' || line[0] == '2') && line[1] == ' ':
		index, tree := line[2], line[3]
		if line[0] == '2' {
			r.renamed++
		}
		if strings.IndexByte("MAT", index) >= 0 {
			r.staged++
		}
		if strings.IndexByte("MT", tree) >= 0 {
			r.modified++
		}
		if index == 'D' || tree == 'D' {
			r.deleted++
		}
	}
}
