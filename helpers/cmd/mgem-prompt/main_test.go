// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"bytes"
	"encoding/json"
	"os"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"
	"testing"
	"time"
)

func TestSettings(t *testing.T) {
	usual := defaults()
	for _, broken := range []string{"", "{", "[1]", "null", `"prompt"`, `{"prompt": "no", "promptFolders": "2"}`} {
		if got := parseSettings([]byte(broken)); got != usual {
			t.Errorf("%q gives %+v", broken, got)
		}
	}
	got := parseSettings([]byte(`{"prompt":false,"promptSudo":false,"promptRemote":false,"promptContainer":false,
		"promptGit":false,"promptCounts":false,"promptTime":false,"promptFolders":2.6,"promptLines":1,"other":1}`))
	if (got != settings{folders: 3, lines: 1}) {
		t.Error(got)
	}
	if got := parseSettings([]byte(`{"promptFolders": 1e300, "promptLines": -4}`)); got.folders != 5 || got.lines != 1 {
		t.Error(got)
	}
}

// The Control Panel and the prompt go by the same usual values and limits.
func TestSettingsAsTheControlPanelHasThem(t *testing.T) {
	text, err := os.ReadFile("../../../qml/Mgem/Settings/Look.js")
	if err != nil {
		t.Skip("the Control Panel is not part of what is built")
	}
	found := map[string]string{}
	for _, m := range regexp.MustCompile(`(?m)^    (prompt\w*): \{ (.*) \},?$`).FindAllStringSubmatch(string(text), -1) {
		found[m[1]] = m[2]
	}
	s := defaults()
	flag := func(on bool) string { return "value: " + strconv.FormatBool(on) }
	number := func(value int, from, to string) string {
		return "value: " + strconv.Itoa(value) + ", from: " + from + ", to: " + to
	}
	want := map[string]string{"prompt": flag(s.on), "promptSudo": flag(s.sudo), "promptRemote": flag(s.remote),
		"promptContainer": flag(s.container), "promptGit": flag(s.git), "promptCounts": flag(s.counts),
		"promptTime": flag(s.took), "promptFolders": number(s.folders, "1", "5"),
		"promptLines": number(s.lines, "1", "2")}
	if len(found) != len(want) {
		t.Errorf("Look.js has %d settings of the prompt, here are %d", len(found), len(want))
	}
	for name, rule := range want {
		if found[name] != rule {
			t.Errorf("%s: Look.js has %q, here it is %q", name, found[name], rule)
		}
	}
}

func TestSettingsFile(t *testing.T) {
	home, host := t.TempDir(), t.TempDir()
	t.Setenv("HOME", home)
	t.Setenv("XDG_CONFIG_HOME", "")
	t.Setenv("DISTROBOX_HOST_HOME", "")
	write := func(folder, text string) {
		path := filepath.Join(folder, "mgem", "settings.json")
		os.MkdirAll(filepath.Dir(path), 0o700)
		os.WriteFile(path, []byte(text), 0o600)
	}
	write(filepath.Join(host, ".config"), `{"promptLines": 1}`)
	if loadSettings().lines != 2 {
		t.Error("another home was read")
	}
	t.Setenv("DISTROBOX_HOST_HOME", host)
	if loadSettings().lines != 1 {
		t.Error("the computer's settings were not read from a home without any")
	}
	write(filepath.Join(home, ".config"), `{"promptFolders": 1}`)
	if s := loadSettings(); s.lines != 2 || s.folders != 1 {
		t.Error("the own file does not go first", s)
	}
}

func TestNamesFromOutside(t *testing.T) {
	var l line
	l.add("", false, "a\x1b[31mb\x07c\nd\u202ee\u2066f\u200fg\xffh\u2028i\u200dj\uf126")
	if l[0].Text != "a?[31mb?c?d?e?f?g?h?i\u200dj\uf126" {
		t.Errorf("%q", l[0].Text)
	}
	l.add("", false, strings.Repeat("é", 100000))
	if got := []rune(l[1].Text); len(got) != longest+1 || got[longest] != '…' {
		t.Error(len(got))
	}
}

func TestPreview(t *testing.T) {
	read := func(given string) (lines [][]part) {
		var out bytes.Buffer
		if err := run([]string{"preview"}, strings.NewReader(given), &out); err != nil {
			t.Fatal(err)
		}
		var found struct{ Lines [][]part }
		if err := json.Unmarshal(out.Bytes(), &found); err != nil {
			t.Fatal(err)
		}
		return found.Lines
	}
	text := func(lines [][]part) (found []string) {
		for _, l := range lines {
			one := ""
			for _, p := range l {
				one += p.Text
			}
			found = append(found, one)
		}
		return found
	}
	want := "|dev [toolbox]  sudo privileges  remote shell on nas|~/garden on \uf126 main [*2 +1 %1 >1] took 12s|❯ "
	if got := strings.Join(text(read("{}")), "|"); got != want {
		t.Error(got)
	}
	short := read(`{"promptLines":1,"promptSudo":false,"promptRemote":false,"promptContainer":false,"promptGit":false,
		"promptTime":false}`)
	if got := text(short); len(got) != 1 || got[0] != "~/garden ❯ " {
		t.Error(got)
	}
	if got := read(`{"prompt":false}`); got == nil || len(got) != 0 {
		t.Error("off:", got)
	}
}

func TestTheTimeThatACommandTook(t *testing.T) {
	for took, want := range map[time.Duration]string{2 * time.Second: "2s", 59900 * time.Millisecond: "59s",
		61 * time.Second: "1m 1s", 3720 * time.Second: "1h 2m"} {
		if got := spelled(took); got != want {
			t.Error(took, got)
		}
	}
}

func TestShownFolder(t *testing.T) {
	for _, c := range []struct {
		cwd, physical, top, home string
		folders                  int
		want                     string
	}{
		{"/home/a", "/home/a", "", "/home/a", 3, "~"},
		{"/home/ab", "/home/ab", "", "/home/a", 3, "/home/ab"},
		{"/", "/", "", "/home/a", 3, "/"},
		{"/a/b/c", "/a/b/c", "", "", 3, "/a/b/c"},
		{"/a/b/c/d", "/a/b/c/d", "", "", 3, "…/b/c/d"},
		{"/home/a/x/repo/y", "/home/a/x/repo/y", "/home/a/x/repo", "/home/a", 3, "…/repo/y"},
		// Reached by a link, the path still begins at the top of the repository.
		{"/home/a/link", "/data/x/repo", "/data/x/repo", "/home/a", 3, "…/repo"},
		{"/home/a", "/home/a", "/home/a", "/home/a", 3, "~"},
	} {
		if got := shownFolder(c.cwd, c.physical, c.top, c.home, c.folders); got != c.want {
			t.Errorf("%+v gives %q", c, got)
		}
	}
}

func TestSudoIsAskedOnlyAfterSudo(t *testing.T) {
	for line, want := range map[string]bool{"  1  sudo ls": true, "  2  a; sudo -i": true, "  3  echo $(sudo id)": true,
		"  4  ./sudo": false, "  5  pseudo": false, "  6  sudoedit x": false, "  7  cat /etc/sudo.conf": false} {
		if withSudo.MatchString(line) != want {
			t.Error(line)
		}
	}
	for line, want := range map[string]bool{"  1  sudo -k": true, "  2* sudo -K ": true, "  3  sudo -k ls": false} {
		if forgetSudo.MatchString(line) != want {
			t.Error(line)
		}
	}
}

func TestAYesOfSudoHoldsForAMinute(t *testing.T) {
	folder := t.TempDir()
	os.WriteFile(filepath.Join(folder, "sudo"), []byte("#!/bin/sh\necho >> "+folder+"/asked\n"), 0o755)
	t.Setenv("PATH", folder+":/usr/bin")
	const now = 1_000_000
	for _, c := range []struct {
		history     string
		asked, want int64
		question    bool
	}{
		{"1  ls", 0, 0, false}, {"1  sudo ls", 0, now, true}, {"", now - 59, now - 59, false},
		{"1  sudo ls", now - 59, now, true}, {"", now - 60, now, true}, {"1  sudo -k", now - 1, 0, false},
		// The last line of the history may be from before.
		{"?   1  sudo ls", 0, now, true}, {"?   1  sudo -k", now - 1, now, true}, {"?   1  ls", 0, 0, false},
		// The clock was set back.
		{"", now + 5, now, true},
	} {
		os.Remove(folder + "/asked")
		got := sudoOpen(c.history, c.asked, now)
		_, err := os.Stat(folder + "/asked")
		if got != c.want || (err == nil) != c.question {
			t.Errorf("%+v: %d, asked %t", c, got, err == nil)
		}
	}
}

// A folder cannot bring a sudo or git of its own.
func TestProgramsAreNotTakenFromTheFolder(t *testing.T) {
	folder := t.TempDir()
	for _, name := range []string{"sudo", "git"} {
		os.WriteFile(filepath.Join(folder, name), []byte("#!/bin/sh\ntouch ran\n"), 0o755)
	}
	os.MkdirAll(filepath.Join(folder, ".git"), 0o700)
	os.WriteFile(filepath.Join(folder, ".git/HEAD"), []byte("ref: refs/heads/main\n"), 0o600)
	t.Chdir(folder)
	t.Setenv("PATH", ".:")
	askSudo()
	readRepository(folder, true)
	if _, err := os.Stat("ran"); err == nil {
		t.Fatal("a program of the folder was run")
	}
}
