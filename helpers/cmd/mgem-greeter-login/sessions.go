// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"errors"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"slices"
	"strings"

	"mgem/helpers/internal/desktop"
	"mgem/helpers/internal/shown"
)

// sessionFolders have the desktops for Wayland. The first that has a file with a name counts.
var sessionFolders = []string{"/usr/local/share/wayland-sessions", "/usr/share/wayland-sessions"}

// session is a desktop that can be started.
type session struct {
	// id is the name of its file without the ending.
	id, name string
	// command is what greetd is to start, each word quoted for the shell, and desktops what XDG_CURRENT_DESKTOP is to be.
	command  []string
	desktops string
}

var (
	validID       = regexp.MustCompile(`^[A-Za-z0-9][A-Za-z0-9._+-]{0,99}$`)
	validDesktops = regexp.MustCompile(`^[A-Za-z0-9._+-]+(:[A-Za-z0-9._+-]+)*$`)
)

// sessions returns the desktops in the folders, sorted by name.
func sessions(folders []string) []session {
	var found []session
	seen := map[string]bool{}
	for _, folder := range folders {
		files, _ := os.ReadDir(folder)
		for _, file := range files {
			id, is := strings.CutSuffix(file.Name(), ".desktop")
			if !is || seen[id] || !validID.MatchString(id) {
				continue
			}
			seen[id] = true
			entry, err := desktop.Read(filepath.Join(folder, file.Name()))
			if err != nil || !offered(entry) {
				continue
			}
			command, err := words(entry.Value("Exec"))
			if err != nil {
				continue
			}
			one := session{id: id, name: shown.Text(entry.Value("Name"), 40, 1), command: command}
			if one.name == "" {
				one.name = id
			}
			names := strings.ReplaceAll(strings.Trim(entry.Value("DesktopNames"), ";"), ";", ":")
			if validDesktops.MatchString(names) {
				one.desktops = names
			}
			found = append(found, one)
		}
	}
	// Two with one name have that of their files with it.
	named := map[string]int{}
	for _, one := range found {
		named[one.name]++
	}
	for at, one := range found {
		if named[one.name] > 1 {
			found[at].name += " (" + one.id + ")"
		}
	}
	slices.SortFunc(found, func(a, b session) int {
		return strings.Compare(strings.ToLower(a.name)+"\x00"+a.id, strings.ToLower(b.name)+"\x00"+b.id)
	})
	return found
}

// offered reports whether a desktop is to be shown and its program is there.
func offered(entry desktop.Entry) bool {
	hidden, _ := entry.Says("NoDisplay")
	if hidden || entry.SaysOff() {
		return false
	}
	needed := entry.Value("TryExec")
	if needed == "" {
		return true
	}
	_, err := exec.LookPath(needed)
	return err == nil
}

// firstSession returns the id of the desktop to begin with: the last one, else MGEM, else the first.
func firstSession(all []session, before string) string {
	for _, wanted := range []string{before, "mgem"} {
		if slices.ContainsFunc(all, func(one session) bool { return one.id == wanted }) {
			return wanted
		}
	}
	if len(all) == 0 {
		return ""
	}
	return all[0].id
}

var errWords = errors.New("a command that cannot be read")

// words takes an Exec line apart as the specification of .desktop files says, and quotes each word for the
// shell that greetd hands the command to. Places for files are left out, as there are none.
func words(line string) ([]string, error) {
	var found []string
	word, inWord, inQuotes := strings.Builder{}, false, false
	end := func() {
		if inWord {
			found = append(found, "'"+strings.ReplaceAll(word.String(), "'", `'\''`)+"'")
		}
		word.Reset()
		inWord = false
	}
	for at := 0; at < len(line); at++ {
		b := line[at]
		switch {
		case b == 0 || b == '\n' || b == '\r':
			return nil, errWords
		case b == '"':
			inQuotes, inWord = !inQuotes, true
		case b == '\\' && inQuotes:
			at++
			if at == len(line) || !strings.ContainsRune("\"`$\\", rune(line[at])) {
				return nil, errWords
			}
			word.WriteByte(line[at])
		case b == '%':
			at++
			if at == len(line) {
				return nil, errWords
			}
			if line[at] == '%' {
				word.WriteByte('%')
				inWord = true
			}
		case (b == ' ' || b == '\t') && !inQuotes:
			end()
		default:
			word.WriteByte(b)
			inWord = true
		}
	}
	end()
	if inQuotes || len(found) == 0 {
		return nil, errWords
	}
	return found, nil
}

// environment is what greetd gives the session and PAM.
func (s session) environment() []string {
	given := []string{"XDG_SESSION_TYPE=wayland", "XDG_SESSION_DESKTOP=" + s.id, "DESKTOP_SESSION=" + s.id}
	if s.desktops != "" {
		given = append(given, "XDG_CURRENT_DESKTOP="+s.desktops)
	}
	return given
}
