// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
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
	// mostPeople is how many can be chosen. In a place with more, everyone types the login name.
	mostPeople = 100
)

// account is someone who can be chosen.
type account struct {
	uid uint32
	// name is the login name, which stays in this program, and shown the full name.
	name, shown string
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
// left out, and so is one whose full name is a single word that looks like a login name, since anyone can change the own
// full name and nobody is to read a login name here. Two whose names look the same get a number.
func (a accounts) people() ([]account, error) {
	least, most := a.limit("UID_MIN", 1000), a.limit("UID_MAX", 60000)
	logins := map[string]bool{}
	for line := range strings.Lines(a.known) {
		login, _, _ := strings.Cut(line, ":")
		logins[alike(login)] = true
	}
	var found []account
	for line := range strings.Lines(a.known) {
		parts := strings.Split(strings.TrimSuffix(line, "\n"), ":")
		if len(parts) != 7 {
			continue
		}
		uid, err := strconv.ParseUint(parts[2], 10, 32)
		if err != nil || uid < least || uid > most || !a.logsIn(parts[6]) {
			continue
		}
		full, _, _ := strings.Cut(parts[4], ",")
		full = shown.Text(full, longestName, 1)
		if full == "" || logins[alike(full)] && !severalWords(full) {
			continue
		}
		found = append(found, account{uint32(uid), parts[0], full})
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

// logsIn reports whether a shell is one to work in. An account without one has /bin/sh.
func (a accounts) logsIn(shell string) bool {
	if shell == "" {
		shell = "/bin/sh"
	}
	return !slices.Contains([]string{"nologin", "false"}, path.Base(shell)) && slices.Contains(strings.Split(a.shells, "\n"), shell)
}

// keep writes down who and what was chosen, for the next time.
func (d *desk) keep(now last) {
	data, _ := json.Marshal(now)
	if err := whole.Write(d.kept, append(data, '\n'), 0o600); err != nil {
		fmt.Fprintln(os.Stderr, "The choice is not kept:", err)
	}
}
