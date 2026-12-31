// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"os"
	"os/exec"
	"path/filepath"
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

// A filter that the person set up holds, also where a repository says something else under its name.
func TestThePersonsOwnFilterStays(t *testing.T) {
	p := newPlace(t)
	p.sh(`git config --global filter.x.clean 'touch "` + p.path("own") + `"; cat'
		` + oneCommit + `echo '* filter=x' > .gitattributes; git config filter.x.clean "$mark; cat"
		touch -d 2001-01-01 a`)
	r := readRepository(p.path("repo"), true)
	if _, err := os.Stat(p.path("own")); err != nil || p.marked() || r == nil || !r.counted {
		t.Fatalf("own filter run: %v, the repository's: %v, %+v", err == nil, p.marked(), r)
	}
}

func TestGitThatDoesNotReadSettingsFromTheEnvironmentIsNotAsked(t *testing.T) {
	if _, ok := overrides([]byte("local\x00filter.x.clean\nevil\x00")); ok {
		t.Fatal("taken to be heeded")
	}
	found, ok := overrides([]byte("global\x00filter.x.clean\nown\x00local\x00filter.x.clean\nevil\x00" +
		"local\x00filter.y.required\x00local\x00filter.y.other\nz\x00command\x00mgem.probe\nread\x00"))
	want := []setting{{"filter.x.clean", "own"}, {"filter.y.required", "false"}}
	if !ok || len(found) != 2 || found[0] != want[0] || found[1] != want[1] {
		t.Fatalf("%v %v", found, ok)
	}
	// What the environment already has stays, before these.
	got := withSettings([]string{"A=b", "GIT_CONFIG_COUNT=1", "GIT_CONFIG_KEY_0=x.y"}, []setting{{"c.d", "e"}})
	if strings.Join(got, " ") != "A=b GIT_CONFIG_KEY_0=x.y GIT_CONFIG_KEY_1=c.d GIT_CONFIG_VALUE_1=e GIT_CONFIG_COUNT=2" {
		t.Fatal(got)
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
	t.Setenv("PATH", p.path("nothing"))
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
