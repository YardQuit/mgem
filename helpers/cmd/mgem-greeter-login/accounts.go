// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"cmp"
	"context"
	"encoding/json"
	"fmt"
	"os"
	"os/exec"
	"path"
	"slices"
	"strconv"
	"strings"
	"time"
	"unicode"

	"mgem/helpers/internal/shown"
	"mgem/helpers/internal/whole"
)

const (
	// accountTime is how long the system may take to say who there is.
	accountTime = 5 * time.Second
	// longestName is how many letters of a full name are shown.
	longestName = 60
	// longestShell is the same for the path of a shell.
	longestShell = 4096
	// mostPeople is how many can be chosen. In a place with more, everyone types the login name.
	mostPeople = 100
)

// account is someone who can be chosen.
type account struct {
	uid uint32
	// name is the login name, which stays in this program, and shown the full name.
	name, shown string
	shell       string
}

// accounts is what the system says of them.
type accounts struct {
	// known has the lines of /etc/passwd and of every other place with accounts, and limits those of /etc/login.defs.
	known, limits string
	// shells has the lines of /etc/shells. PAM lets nobody in whose shell is not there.
	shells string
	err    error
}

func system() accounts {
	limit, stop := context.WithTimeout(context.Background(), accountTime)
	defer stop()
	known, err := exec.CommandContext(limit, "/usr/bin/getent", "passwd").Output()
	limits, _ := os.ReadFile("/etc/login.defs")
	shells, _ := os.ReadFile("/etc/shells")
	return accounts{string(known), string(limits), string(shells), err}
}

// people returns the persons among the accounts, in the order of their numbers, by their full names. Who has none is
// left out, and so is one whose full name is a single word that looks like a login name, since anyone can change
// the own full name and nobody is to read a login name here. Two whose names look the same get a number.
func (a accounts) people() ([]account, error) {
	logins := map[string]bool{}
	for line := range strings.Lines(a.known) {
		login, _, _ := strings.Cut(line, ":")
		logins[alike(login)] = true
	}
	var found []account
	for _, one := range a.persons() {
		if !a.listed(one.shell) || one.shown == "" || logins[alike(one.shown)] && !severalWords(one.shown) {
			continue
		}
		found = append(found, one)
	}
	slices.SortStableFunc(found, func(a, b account) int { return int(int64(a.uid) - int64(b.uid)) })
	if len(found) > mostPeople {
		found = nil
	}
	taken := map[string]bool{}
	for at := range found {
		name := found[at].shown
		for number := 2; taken[alike(found[at].shown)]; number++ {
			found[at].shown = fmt.Sprintf("%s (%d)", name, number)
		}
		taken[alike(found[at].shown)] = true
	}
	return found, a.err
}

// persons returns the accounts that have a number of a person and a shell to work in, as they stand.
func (a accounts) persons() []account {
	least, most := a.limit("UID_MIN", 1000), a.limit("UID_MAX", 60000)
	var found []account
	for line := range strings.Lines(a.known) {
		parts := strings.Split(strings.TrimSuffix(line, "\n"), ":")
		if len(parts) != 7 {
			continue
		}
		uid, err := strconv.ParseUint(parts[2], 10, 32)
		// Without a shell it is /bin/sh.
		shell := cmp.Or(parts[6], "/bin/sh")
		if err != nil || uid < least || uid > most || slices.Contains([]string{"nologin", "false"}, path.Base(shell)) {
			continue
		}
		full, _, _ := strings.Cut(parts[4], ",")
		found = append(found, account{uint32(uid), parts[0], shown.Text(full, longestName, 1), shell})
	}
	return found
}

// unlisted says for each person with a shell that is not in /etc/shells that the login screen does not let them in, and
// what mends it. It is for an administrator and has login names, which the login screen never shows.
func (a accounts) unlisted() []string {
	var found []string
	for _, one := range a.persons() {
		if !a.listed(one.shell) {
			found = append(found, fmt.Sprintf("%s cannot log in at MGEM's login screen until /etc/shells has this line: %s",
				shown.Text(one.name, longestName, 1), shown.Text(one.shell, longestShell, 1)))
		}
	}
	return found
}

// listed reports whether a shell is in /etc/shells.
func (a accounts) listed(shell string) bool {
	return slices.Contains(strings.Split(a.shells, "\n"), shell)
}

// limit returns a number of /etc/login.defs, or the usual one.
func (a accounts) limit(name string, usual uint64) uint64 {
	for line := range strings.Lines(a.limits) {
		if parts := strings.Fields(line); len(parts) >= 2 && parts[0] == name {
			if number, err := strconv.ParseUint(parts[1], 10, 32); err == nil {
				return number
			}
		}
	}
	return usual
}

// severalWords reports whether a name has two words or more, as that of a person. Signs and figures make no word.
func severalWords(name string) bool {
	words := 0
	for _, word := range strings.Fields(name) {
		if strings.ContainsFunc(word, unicode.IsLetter) {
			words++
		}
	}
	return words > 1
}

// keep writes down who and what was chosen, for the next time.
func (d *desk) keep(now last) {
	data, _ := json.Marshal(now)
	if err := whole.Write(d.kept, append(data, '\n'), 0o600); err != nil {
		fmt.Fprintln(os.Stderr, "The choice is not kept:", err)
	}
}
