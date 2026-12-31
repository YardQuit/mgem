// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"context"
	"os"
	"os/exec"
	"path/filepath"
	"slices"
	"strconv"
	"strings"
	"syscall"
	"testing"
	"time"
)

// place is a folder with a home of its own, in which git knows nothing of the person who runs the test.
type place struct {
	t      *testing.T
	folder string
	marker string // what a program writes that must not be run
}

func newPlace(t *testing.T) *place {
	folder := t.TempDir()
	p := &place{t, folder, filepath.Join(folder, "ran")}
	home := filepath.Join(folder, "home")
	os.Mkdir(home, 0o700)
	t.Setenv("HOME", home)
	t.Setenv("XDG_CONFIG_HOME", "")
	t.Setenv("GIT_CONFIG_SYSTEM", "/dev/null")
	for _, name := range []string{"GIT_AUTHOR_NAME", "GIT_COMMITTER_NAME"} {
		t.Setenv(name, "a")
	}
	for _, name := range []string{"GIT_AUTHOR_EMAIL", "GIT_COMMITTER_EMAIL"} {
		t.Setenv(name, "a@example.com")
	}
	return p
}

func (p *place) path(name string) string { return filepath.Join(p.folder, name) }

// sh runs a script in the folder, where $mark is the command that leaves the marker.
func (p *place) sh(script string) {
	p.t.Helper()
	command := exec.Command("bash", "-ec", script)
	command.Dir = p.folder
	command.Env = append(os.Environ(), "mark=touch "+p.marker)
	if out, err := command.CombinedOutput(); err != nil {
		p.t.Fatalf("%v\n%s", err, out)
	}
}

func (p *place) marked() bool {
	_, err := os.Stat(p.marker)
	return err == nil
}

const oneCommit = `git init -q -b main repo; cd repo; echo one > a; git add a; git commit -qm one; `

// Each of these repositories has something that "git status" runs, which the test shows first, or it would
// prove nothing. Looking at it for the prompt runs none of them.
func TestNothingInARepositoryIsRun(t *testing.T) {
	// The file is as before, but its time is not, so git reads it anew, through its filters.
	const stale = `touch -d 2001-01-01 a; `
	cases := map[string]string{
		"fsmonitor": oneCommit + `git config core.fsmonitor "$mark;"`,
		"clean filter": oneCommit + `echo '* filter=x' > .gitattributes; git config filter.x.clean "$mark; cat"; ` +
			stale,
		"required filter": oneCommit + `echo '* filter=x' > .git/info/attributes; git config filter.x.required true
			git config filter.x.clean "$mark; cat"; ` + stale,
		"process filter": oneCommit + `echo '* filter=x' > .gitattributes; git config filter.x.process "$mark"; ` + stale,
		"filter with = and a space in its name": oneCommit + `echo '* filter=a=b' > .gitattributes
			git config "filter.a=b.clean" "$mark; cat"; ` + stale,
		"filter from an included file": oneCommit + `echo '* filter=x' > .gitattributes
			printf '[filter "x"]\n\tclean = "%s; cat"\n' "$mark" > ../included; git config include.path ../../included; ` +
			stale,
		"filter in the settings of a work tree": oneCommit + `echo '* filter=x' > .gitattributes
			git config extensions.worktreeConfig true; git config --worktree filter.x.clean "$mark; cat"; ` + stale,
		"filter in a git folder named by a file": `git init -q -b main --separate-git-dir="$PWD/elsewhere" repo
			cd repo; echo one > a; git add a; git commit -qm one; echo '* filter=x' > .gitattributes
			git config filter.x.clean "$mark; cat"; ` + stale,
		"hook after the index is written": oneCommit + `printf '#!/bin/sh\n%s\n' "$mark" > .git/hooks/post-index-change
			chmod +x .git/hooks/post-index-change; ` + stale,
		"submodule": `git init -q -b main sub; cd sub; echo one > a; git add a; git commit -qm one; cd ..
			` + oneCommit + `git -c protocol.file.allow=always submodule --quiet add ../sub sub; git commit -qm two
			git -C sub config core.fsmonitor "$mark;"; echo '* filter=x' > .git/modules/sub/info/attributes
			git -C sub config filter.x.clean "$mark; cat"; touch -d 2001-01-01 sub/a`,
		"fetching what a clone left out": oneCommit + `tree=$(git rev-parse HEAD^{tree})
			rm -f .git/objects/${tree:0:2}/${tree:2}; git config core.repositoryformatversion 1
			git config extensions.partialClone evil; git config remote.evil.promisor true
			git config remote.evil.url "ext::sh -c touch% ${mark#touch }"; git config protocol.ext.allow always`,
	}
	for name, script := range cases {
		t.Run(name, func(t *testing.T) {
			p := newPlace(t)
			p.sh(script)
			plain := exec.Command("git", "status")
			plain.Dir = p.path("repo")
			out, _ := plain.CombinedOutput()
			if !p.marked() {
				t.Fatalf("plain git does not run it here, so nothing is shown:\n%s", out)
			}
			os.Remove(p.marker)
			// The index may have been written anew by that.
			p.sh(`find repo -name a -type f -exec touch -d 2002-02-02 {} +`)
			r := readRepository(p.path("repo"), true)
			if p.marked() {
				t.Fatal("something of the repository was run")
			}
			if r == nil || r.branch != "main" {
				t.Fatalf("not read: %+v", r)
			}
		})
	}
}

// No filter runs, also one that the person or the system set up: such a program, as git-lfs does, can take what
// to run from the repository's own settings.
func TestNoFilterRunsWhoeverSetItUp(t *testing.T) {
	// As git-lfs does, it runs what the repository's settings name under a name of its own.
	const helper = `'sh -c "$(git config tool.extension)"; cat'`
	for scope, set := range map[string]string{
		"the person's": `git config --global filter.x.clean ` + helper,
		"the system's": `git config --file "$GIT_CONFIG_SYSTEM" filter.x.clean ` + helper,
		"a required process": `git config --global filter.x.process 'sh -c "$(git config tool.extension)"'
			git config --global filter.x.required true`,
	} {
		t.Run(scope, func(t *testing.T) {
			p := newPlace(t)
			t.Setenv("GIT_CONFIG_SYSTEM", p.path("system"))
			p.sh(set + "\n" + oneCommit + `echo '* filter=x' > .git/info/attributes
				git config tool.extension "$mark"; touch -d 2001-01-01 a`)
			plain := exec.Command("git", "status")
			plain.Dir = p.path("repo")
			out, _ := plain.CombinedOutput()
			if !p.marked() {
				t.Fatalf("plain git does not run it here, so nothing is shown:\n%s", out)
			}
			os.Remove(p.marker)
			p.sh(`touch -d 2002-02-02 repo/a`)
			r := readRepository(p.path("repo"), true)
			if p.marked() || r == nil || !r.counted || r.modified != 0 {
				t.Fatalf("run: %v, %+v", p.marked(), r)
			}
		})
	}
}

// What a filter would rewrite, as git-lfs does, is not counted while git's index knows it by its size and time,
// and is counted as changed once it has to be read.
func TestAFilteredFileIsKnownByItsTime(t *testing.T) {
	p := newPlace(t)
	p.sh(`git config --global filter.p.clean 'sed s/.*/pointer/'; git config --global filter.p.smudge 'sed s/.*/large/'
		git init -q -b main repo; cd repo; echo '* filter=p' > .git/info/attributes; echo large > a
		touch -d 2001-01-01 a; git add a; git commit -qm one`)
	if r := readRepository(p.path("repo"), true); r == nil || !r.counted || r.modified != 0 {
		t.Fatalf("%+v", r)
	}
	p.sh(`touch -d 2002-02-02 repo/a`)
	if r := readRepository(p.path("repo"), true); r == nil || r.modified != 1 {
		t.Fatalf("%+v", r)
	}
}

// A git that PATH finds first may be a script that runs what a repository says.
func TestALibraryInTheRepositoryIsNotLoaded(t *testing.T) {
	p := newPlace(t)
	// It has the names that git looks for in the real one.
	p.sh(oneCommit + `lib=$(ldd /usr/bin/git | sed -n 's/^\s*\(libpcre2-8[^ ]*\) .*/\1/p'); test "$lib"
		{ nm -D /usr/bin/git | sed -n 's/^ *U \(pcre2_[a-z0-9_]*\).*/int \1(void) { return 0; }/p'
			printf '#include <fcntl.h>\n__attribute__((constructor)) void f(void) { creat("%s", 0600); }' \
				"${mark#touch }"; } > ../l.c; cc -shared -fPIC -o "$lib" ../l.c`)
	// What "$LD_LIBRARY_PATH:/opt/lib" gives where nothing was set: the empty part is the current folder.
	t.Setenv("LD_LIBRARY_PATH", ":/opt/lib")
	plain := exec.Command("/usr/bin/git", "status")
	plain.Dir = p.path("repo")
	out, _ := plain.CombinedOutput()
	if !p.marked() {
		t.Fatalf("plain git does not load it here, so nothing is shown:\n%s", out)
	}
	os.Remove(p.marker)
	r := readRepository(p.path("repo"), true)
	if p.marked() {
		t.Fatal("the library was loaded")
	}
	if r == nil || !r.counted || r.untracked != 1 {
		t.Fatalf("not read: %+v", r)
	}
}

func TestAnotherGitInPATHIsNotRun(t *testing.T) {
	p := newPlace(t)
	p.sh(oneCommit + `mkdir ../bin; printf '#!/bin/sh\n%s\nexec /usr/bin/git "$@"\n' "$mark" > ../bin/git
		chmod +x ../bin/git`)
	t.Setenv("PATH", p.path("bin")+":"+os.Getenv("PATH"))
	if r := readRepository(p.path("repo"), true); r == nil || !r.counted || p.marked() {
		t.Fatalf("run: %v, %+v", p.marked(), r)
	}
}

// Git itself cannot start a program, whatever setting would have it do so.
func TestGitCannotStartAProgram(t *testing.T) {
	p := newPlace(t)
	p.sh(oneCommit + `echo '* filter=x' > .git/info/attributes; git config filter.x.clean "$mark; cat"
		touch -d 2001-01-01 a`)
	path, _ := exec.LookPath(gitPath)
	held := confined(path, func() {
		command := exec.Command(path, "status")
		command.Dir = p.path("repo")
		command.CombinedOutput()
	})
	if !held {
		t.Skip("this kernel has no Landlock")
	}
	if p.marked() {
		t.Fatal("a filter ran")
	}
}

// A partial clone's fetch, held by what the repository names, does not hold the prompt.
func TestWhatGitStartsEndsWithIt(t *testing.T) {
	p := newPlace(t)
	p.sh(oneCommit + `tree=$(git rev-parse HEAD^{tree}); rm -f .git/objects/${tree:0:2}/${tree:2}
		git config core.repositoryformatversion 1; git config extensions.partialClone o
		git config remote.o.promisor true; mkdir .git/remotes; mkfifo .git/remotes/o`)
	done := make(chan bool)
	go func() {
		readRepository(p.path("repo"), true)
		done <- true
	}()
	select {
	case <-done:
	case <-time.After(3 * time.Second):
		t.Fatal("held up")
	}
}

func TestGitThatDoesNotReadSettingsFromTheEnvironmentIsNotAsked(t *testing.T) {
	if _, ok := overrides([]byte("filter.x.clean\x00")); ok {
		t.Fatal("taken to be heeded")
	}
	found, ok := overrides([]byte("filter.a.b.clean\x00filter.a.b.clean\x00filter.y.required\x00filter.y.other\x00" +
		"mgem.probe\x00"))
	want := []setting{{"filter.a.b.clean", ""}, {"filter.y.required", "false"}}
	if !ok || !slices.Equal(found, want) {
		t.Fatalf("%v %v", found, ok)
	}
	// What the environment already has stays, before these.
	got := withSettings([]string{"A=b", "GIT_CONFIG_COUNT=1", "GIT_CONFIG_KEY_0=x.y"}, []setting{{"c.d", "e"}})
	if strings.Join(got, " ") != "A=b GIT_CONFIG_KEY_0=x.y GIT_CONFIG_KEY_1=c.d GIT_CONFIG_VALUE_1=e GIT_CONFIG_COUNT=2" {
		t.Fatal(got)
	}
}

// Like git, the search stops at another file system and at what GIT_CEILING_DIRECTORIES names, and it does not
// look above the home.
func TestHowFarUpARepositoryIsLookedFor(t *testing.T) {
	p := newPlace(t)
	p.sh("mkdir -p above/.git above/home/in above/other/in; touch above/home/marker")
	home, above := p.path("above/home"), p.path("above")
	t.Setenv("HOME", home)
	t.Setenv("GIT_CEILING_DIRECTORIES", "")
	t.Setenv("GIT_DISCOVERY_ACROSS_FILESYSTEM", "")
	if got := findRepository(home + "/in"); got != "" {
		t.Error("above the home:", got)
	}
	if got := findRepository(above + "/other/in"); got != above {
		t.Error("outside the home:", got)
	}
	t.Setenv("GIT_CEILING_DIRECTORIES", "relative:"+above+"/other")
	if got := findRepository(above + "/other/in"); got != "" {
		t.Error("above a ceiling:", got)
	}
	t.Setenv("GIT_CEILING_DIRECTORIES", "")
	real := deviceOf
	defer func() { deviceOf = real }()
	deviceOf = func(folder string) uint64 {
		if folder == above {
			return 1
		}
		return 2
	}
	if got := findRepository(above + "/other/in"); got != "" {
		t.Error("over to another file system:", got)
	}
	t.Setenv("GIT_DISCOVERY_ACROSS_FILESYSTEM", "true")
	if got := findRepository(above + "/other/in"); got != above {
		t.Error("told to cross:", got)
	}
}

// What is made to hold a reader up does not.
func TestStrangeFilesDoNotHoldUp(t *testing.T) {
	fifo := func(t *testing.T, path string) {
		os.Remove(path)
		if err := syscall.Mkfifo(path, 0o600); err != nil {
			t.Fatal(err)
		}
	}
	cases := map[string]func(*testing.T, *place){
		".git is a pipe":        func(t *testing.T, p *place) { p.sh("mkdir repo"); fifo(t, p.path("repo/.git")) },
		".git is a link to one": func(t *testing.T, p *place) { p.sh("mkdir repo; mkfifo pipe; ln -s ../pipe repo/.git") },
		".git names one": func(t *testing.T, p *place) {
			p.sh("mkdir repo; mkfifo pipe; echo 'gitdir: ../pipe' > repo/.git")
		},
		"HEAD is a pipe": func(t *testing.T, p *place) { p.sh(oneCommit); fifo(t, p.path("repo/.git/HEAD")) },
		"HEAD is huge": func(t *testing.T, p *place) {
			p.sh(oneCommit + "truncate -s 1G .git/HEAD")
		},
		"the settings are a pipe": func(t *testing.T, p *place) { p.sh(oneCommit); fifo(t, p.path("repo/.git/config")) },
		"a state file is a pipe": func(t *testing.T, p *place) {
			p.sh(oneCommit + "mkdir .git/rebase-merge; mkfifo .git/rebase-merge/msgnum .git/rebase-merge/end")
		},
		".git is a folder of nothing": func(t *testing.T, p *place) { p.sh("mkdir -p repo/.git") },
	}
	for name, make := range cases {
		t.Run(name, func(t *testing.T) {
			p := newPlace(t)
			make(t, p)
			start := time.Now()
			readRepository(p.path("repo"), true)
			if took := time.Since(start); took > gitTime+500*time.Millisecond {
				t.Fatal("held up for", took)
			}
		})
	}
}

func TestBareRepositoryInsideIsNotTaken(t *testing.T) {
	p := newPlace(t)
	p.sh(`mkdir repo; cd repo; mkdir .git; git init -q --bare .; git config core.bare false
		git config core.worktree "$PWD"; git config core.fsmonitor "$mark;"`)
	readRepository(p.path("repo"), true)
	if p.marked() {
		t.Fatal("something of the repository was run")
	}
}

func TestAnotherRepositoryInTheEnvironmentIsNotRead(t *testing.T) {
	p := newPlace(t)
	p.sh(oneCommit + `cd ..; git init -q -b other second`)
	t.Setenv("GIT_DIR", p.path("second/.git"))
	if r := readRepository(p.path("repo"), true); r == nil || r.branch != "main" {
		t.Fatalf("%+v", r)
	}
}

func TestGitMissing(t *testing.T) {
	p := newPlace(t)
	p.sh(oneCommit)
	gitPath = p.path("nothing")
	defer func() { gitPath = "/usr/bin/git" }()
	r := readRepository(p.path("repo"), true)
	if r == nil || r.branch != "main" || r.counted || r.late {
		t.Fatalf("%+v", r)
	}
}

func TestCounting(t *testing.T) {
	r := &repository{}
	r.parse(strings.NewReader("# branch.oid 0123456789012345678901234567890123456789\n# branch.head main\n" +
		"# branch.upstream origin/main\n# branch.ab +2 -3\n# stash 4\n1 .M N... a\n1 M. N... b\n1 A. N... c\n" +
		"1 .D N... d\n1 D. N... e\n2 R. N... f\tg\nu UU N... h\n? i\n? " + strings.Repeat("j", 1<<17) + "\n? k\n"))
	want := repository{branch: "main", commit: "0123456789012345678901234567890123456789", upstream: "origin/main",
		conflicted: 1, deleted: 2, renamed: 1, modified: 1, staged: 2, untracked: 3, ahead: 2, behind: 3, stashed: 4}
	if *r != want {
		t.Fatalf("%+v", *r)
	}
}

// When git's time is up, what it has started is ended with it, so that nothing keeps its output open.
func TestWhatGitStartsIsKilledWithIt(t *testing.T) {
	folder := t.TempDir()
	ctx, cancel := context.WithTimeout(context.Background(), 200*time.Millisecond)
	defer cancel()
	// A shell stands in for git, with a program of its own that outlives it.
	command := gitCommand(ctx, "/usr/bin/sh", folder, os.Environ(), []string{"-c", "sleep 30 & echo $! > pid; wait"})
	command.Run()
	text, err := os.ReadFile(filepath.Join(folder, "pid"))
	if err != nil {
		t.Fatal(err)
	}
	pid, _ := strconv.Atoi(strings.TrimSpace(string(text)))
	for range 100 {
		// One that has ended and is not yet waited for counts as gone.
		stat, err := os.ReadFile("/proc/" + strconv.Itoa(pid) + "/stat")
		if err != nil || strings.Contains(string(stat), ") Z ") {
			return
		}
		time.Sleep(10 * time.Millisecond)
	}
	syscall.Kill(pid, syscall.SIGKILL)
	t.Fatal("left running")
}
