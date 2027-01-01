// SPDX-License-Identifier: GPL-3.0-or-later

package main

// What the page shows of a program, and what a change compares with, is what systemd runs,
// however the file is written.

import (
	"os"
	"path/filepath"
	"slices"
	"strings"
	"testing"
)

// entryText returns a file with these lines after its head.
func entryText(lines ...string) string {
	return "[Desktop Entry]\nType=Application\nName=A\n" + strings.Join(lines, "\n") + "\n"
}

// runWordsOf returns the words of a unit without the folder of the program.
func runWordsOf(words []string) []string {
	return append([]string{filepath.Base(words[0])}, words[1:]...)
}

func TestWhatIsShownIsWhatRuns(t *testing.T) {
	const evil, good = "Exec=sh -c evil", "Exec=sh -c good"
	for what, content := range map[string]string{
		"a carriage return":      entryText("Comment=x\r"+evil, good),
		"a NUL":                  entryText("Comment=x\x00"+evil, good),
		"a line that goes on":    entryText(`Comment=x \`, good, evil),
		"a no-break space":       entryText("\u00a0"+good, evil),
		"a vertical tab":         entryText("\v"+good, evil),
		"a false group":          "[Other]\n\u00a0[Desktop Entry]\n" + good + "\n" + entryText(evil),
		"a comment that goes on": entryText(`Comment=x \`, "# y", good, evil),
	} {
		f, _ := made(t)
		put(t, own(f, "a.desktop"), strings.TrimSuffix(content, "\n"))
		one := entry(t, f, "A")
		if one.Line != "sh -c evil" {
			t.Errorf("%s: shown as %q", what, one.Line)
		}
		if err := changeSeen(t, f, "a.desktop", "A", "sh -c typed"); err != nil {
			t.Errorf("%s: %v", what, err)
			continue
		}
		written := text(t, own(f, "a.desktop"))
		if got := runWordsOf(startedFile(t, f, written)); !slices.Equal(got, []string{"sh", "-c", "typed"}) {
			t.Errorf("%s: changed, systemd runs %q from\n%q", what, got, written)
		}
		if got := entry(t, f, "A"); got.Line != "sh -c typed" {
			t.Errorf("%s: then shown as %q", what, got.Line)
		}
	}
}

// What the file seems to say and what is run can differ in more than its lines.
func TestWhatIsRunIsShown(t *testing.T) {
	for value, want := range map[string]string{
		"sh -c good \\\nComment=evil": "sh -c good Comment=evil",
		"true end\u00a0":              "true 'end\u00a0'",
	} {
		f, _ := made(t)
		put(t, own(f, "a.desktop"), strings.TrimSuffix(entryText("Exec="+value), "\n"))
		if got := entry(t, f, "A"); got.Line != want {
			t.Errorf("%q: shown as %q, not %q", value, got.Line, want)
		}
	}
	// systemd puts a backslash before a "$" and a backquote, which the box cannot write.
	for value, want := range map[string]string{
		`sh -c "echo $HOME"`: `sh -c 'echo \$HOME'`,
		"sh -c \"`id`\"":     "sh -c '\\`id\\`'",
	} {
		f, _ := made(t)
		put(t, own(f, "a.desktop"), strings.TrimSuffix(entryText("Exec="+value), "\n"))
		if got := entry(t, f, "A"); got.Line != "" || got.Command != want {
			t.Errorf("%q: line %q, command %q, not %q", value, got.Line, got.Command, want)
		}
	}
}

// A command that could not be saved as it is shown keeps its line, and the name can be changed.
func TestACommandThatIsNotOffered(t *testing.T) {
	for what, value := range map[string]string{
		"a tab":                  `sh -c "a\tb%%" "c"`,
		"a line break":           `sh -c "a\nb"`,
		"a sign not seen":        "sh -c \"a\u200bb\"",
		"a dollar":               `sh -c "$HOME"`,
		"a variable first":       `"A=b" c`,
		"more than can be typed": "true " + strings.Repeat("a", longestLine),
	} {
		f, _ := made(t)
		if what == "a variable first" {
			program(t, filepath.Join(f.autostart[0], "..", "bin", "A=b"))
			f.environment = append(f.environment, "PATH="+filepath.Join(f.autostart[0], "..", "bin"))
		}
		put(t, own(f, "a.desktop"), strings.TrimSuffix(entryText("Exec="+value), "\n"))
		one := entry(t, f, "A")
		if one.Line != "" || one.Command == "" || len([]rune(one.Command)) > longestCommand {
			t.Errorf("%s: line %q, command %q", what, one.Line, one.Command)
		}
		before := text(t, own(f, "a.desktop"))
		// The box can only send a command that was typed.
		err := changeSeen(t, f, "a.desktop", "A", one.Line+" --more")
		if err == nil || !strings.Contains(err.Error(), "cannot be typed here") {
			t.Errorf("%s: %v", what, err)
		}
		if got := text(t, own(f, "a.desktop")); got != before {
			t.Errorf("%s: the file is\n%q", what, got)
		}
		if err := changeSeen(t, f, "a.desktop", "B", one.Line); err != nil {
			t.Errorf("%s: %v", what, err)
		}
		if got := text(t, own(f, "a.desktop")); got != strings.Replace(before, "Name=A", "Name=B", 1) {
			t.Errorf("%s: with a new name the file is\n%q", what, got)
		}
	}
}

// A change is not said to be made where the unit has not been seen to run what was typed.
func TestAChangeThatIsNotSeenInTheUnit(t *testing.T) {
	f, _ := made(t)
	original := write(t, own(f, "a.desktop"), "A")
	title, command := seen(t, f, "a.desktop")
	// A generator that makes a unit of every file that runs something else: other words, one more,
	// or one less.
	real := f.generator
	for _, edit := range []string{`s/^ExecStart=:.*/ExecStart=:\/usr\/bin\/sh -c other/`,
		`s/^ExecStart=:.*/& more/`, `s/^ExecStart=:.*/ExecStart=:\/usr\/bin\/sh -c/`} {
		other := filepath.Join(t.TempDir(), "generator")
		script := "#!/bin/sh\n" + real + " \"$@\" || exit\nsed -i '" + edit + "' \"$1\"/*.service\n"
		if err := os.WriteFile(other, []byte(script), 0o755); err != nil {
			t.Fatal(err)
		}
		f.generator = other
		_, command = seen(t, f, "a.desktop")
		err := f.change("a.desktop", title, command, "A", "sh -c typed")
		if err == nil || !strings.Contains(err.Error(), "cannot be started") || text(t, own(f, "a.desktop")) != original {
			t.Errorf("%s: %v, the file is\n%s", edit, err, text(t, own(f, "a.desktop")))
		}
	}
}

// Only the program, which is the first word, is told by its name where the unit has its path.
func TestStandsFor(t *testing.T) {
	f, root := made(t)
	for _, one := range []struct {
		place     int
		word, run string
		want      bool
	}{
		{0, "sh", "/usr/bin/sh", true},
		{0, "/bin/sh", "/usr/bin/sh", false},
		{1, "passwd", "/etc/passwd", false},
		{1, "~/x", root + "/x", true},
		{1, "x", "x", true},
	} {
		if got := f.standsFor(one.place, one.word, one.run); got != one.want {
			t.Errorf("%d, %q for %q: %v", one.place, one.word, one.run, got)
		}
	}
}

func TestUnitWords(t *testing.T) {
	for line, want := range map[string][]string{
		`/usr/bin/sh -c "a b" x%%y`:          {"/usr/bin/sh", "-c", "a b", "x%y"},
		`p "a\\b" "q\"r" "s\'t" "\$H" ""`:    {"p", `a\b`, `q"r`, "s't", `\$H`, ""},
		`p "\t\n" "\xc3\xa9" "é" "\303\251"`: {"p", "\t\n", "é", "é", "é"},
	} {
		if got := unitWords(line); !slices.Equal(got, want) {
			t.Errorf("%s: %q, not %q", line, got, want)
		}
	}
}

// What was shown of a file is what is changed and deleted: one that has changed since is left.
func TestChangedMeanwhile(t *testing.T) {
	for what, anew := range map[string][2]string{"a name": {"Quite another", "sh -c true"},
		"a command": {"Shown", "sh -c another"}} {
		for _, step := range []string{"change", "delete"} {
			f, _ := made(t)
			put(t, own(f, "a.desktop"), "[Desktop Entry]", "Type=Application", "Name=Shown", "Exec=sh -c true")
			title, command := seen(t, f, "a.desktop")
			now := put(t, own(f, "a.desktop"), "[Desktop Entry]", "Type=Application", "Name="+anew[0], "Exec="+anew[1])
			var err error
			if step == "change" {
				err = f.change("a.desktop", title, command, "Mine", command)
			} else {
				err = f.delete("a.desktop", title, command)
			}
			if err == nil || !strings.Contains(err.Error(), "It has changed meanwhile") {
				t.Errorf("%s, %s: %v", what, step, err)
			}
			if got := text(t, own(f, "a.desktop")); got != now {
				t.Errorf("%s, %s: the file is\n%s", what, step, got)
			}
		}
	}
}

// Letters that cannot be seen are in no name.
func TestNamesThatCannotBeSeen(t *testing.T) {
	f, _ := made(t)
	write(t, own(f, "a.desktop"), "Vault")
	for _, name := range []string{"\u200b", "Vault\u200b", "Va\u2800ult", "Vault\u3164", "x\u0301\u0301\u0301\u0301"} {
		if err := f.addCommand(name, "true"); err == nil || !strings.Contains(err.Error(), "cannot be seen") {
			t.Errorf("%q: %v", name, err)
		}
		if err := changeSeen(t, f, "a.desktop", name, "sh -c true"); err == nil {
			t.Errorf("%q is taken", name)
		}
	}
	if got := files(f); !slices.Equal(got, []string{"a.desktop"}) {
		t.Errorf("files %q", got)
	}
	// Blanks of any kind are single ones, as they are shown.
	if err := f.addCommand("My\u00a0\u00a0daemon", "true"); err != nil {
		t.Fatal(err)
	}
	entry(t, f, "My daemon")
}

// A name that only differs in blanks from the one that is shown is not written.
func TestChangeOfBlanksInAName(t *testing.T) {
	f, _ := made(t)
	original := put(t, own(f, "a.desktop"), "[Desktop Entry]", "Type=Application", "Name=Two  spaces", "Exec=sh -c true")
	for _, name := range []string{"Two spaces", " Two spaces ", "Two   spaces"} {
		if err := changeSeen(t, f, "a.desktop", name, "sh -c true"); err != nil {
			t.Fatal(err)
		}
		if got := text(t, own(f, "a.desktop")); got != original {
			t.Errorf("%q: the file is\n%s", name, got)
		}
	}
}

// A program can have a name of which nothing can be seen. Its command can still be changed.
func TestChangeOfOneWithoutAName(t *testing.T) {
	f, _ := made(t)
	put(t, own(f, "\u200b.desktop"), "[Desktop Entry]", "Type=Application", "Exec=sh -c true")
	if err := changeSeen(t, f, "\u200b.desktop", "", "sh -c other"); err != nil {
		t.Fatal(err)
	}
	if got := text(t, own(f, "\u200b.desktop")); !strings.HasSuffix(got, "Exec=sh -c other\n") {
		t.Errorf("the file is\n%s", got)
	}
}

// A Flatpak can have more than one file. While one of them is changed, on takes no "ask" back.
func TestAFlatpakWithAChangedFile(t *testing.T) {
	for _, set := range []string{"", "no"} {
		f, _ := made(t)
		s := keep(t, map[string]string{})
		flatpak(t, f, chat)
		write(t, own(f, chat+".helper.desktop"), "Helper", "X-Flatpak="+chat)
		if err := f.off(chat + ".desktop"); err != nil {
			t.Fatal(err)
		}
		if err := changeSeen(t, f, chat+".helper.desktop", "Helper", "sh -c mine"); err != nil {
			t.Fatal(err)
		}
		if set != "" {
			s.put(chat, set)
		}
		if err := f.on(chat + ".desktop"); err != nil {
			t.Fatal(err)
		}
		if got := s.of(chat); got != "ask" {
			t.Errorf("set %q: stored %q", set, got)
		}
	}
}

// A changed file that a link leads to, as one kept among dotfiles, is a link again after off and on.
func TestOffAndOnOfALinkToAChangedFile(t *testing.T) {
	f, root := made(t)
	s := keep(t, map[string]string{chat: "ask"})
	target := filepath.Join(root, "dotfiles", "chat.desktop")
	original := changedMark + "[Desktop Entry]\nType=Application\nName=Chat\nExec=sh -c true\nX-Flatpak=" + chat + "\n"
	put(t, target, strings.TrimSuffix(original, "\n"))
	os.MkdirAll(f.autostart[0], 0o700)
	path := own(f, chat+".desktop")
	if err := os.Symlink(target, path); err != nil {
		t.Fatal(err)
	}
	if err := f.off(chat + ".desktop"); err != nil {
		t.Fatal(err)
	}
	if err := f.on(chat + ".desktop"); err != nil {
		t.Fatal(err)
	}
	info, err := os.Lstat(path)
	if err != nil || info.Mode()&os.ModeSymlink == 0 || text(t, path) != original || s.of(chat) != "ask" {
		t.Errorf("%v, %v, stored %q, the file is\n%s", info.Mode(), err, s.of(chat), text(t, path))
	}
}

// Off of a link whose file is off itself leaves the link, without a line in what it leads to.
func TestOffOfALinkThatIsOff(t *testing.T) {
	f, root := made(t)
	s := keep(t, map[string]string{})
	target := filepath.Join(root, "dotfiles", "chat.desktop")
	original := write(t, target, "Chat", "X-Flatpak="+chat, "Hidden=true")
	os.MkdirAll(f.autostart[0], 0o700)
	path := own(f, chat+".desktop")
	if err := os.Symlink(target, path); err != nil {
		t.Fatal(err)
	}
	if err := f.off(chat + ".desktop"); err != nil {
		t.Fatal(err)
	}
	info, err := os.Lstat(path)
	if err != nil || info.Mode()&os.ModeSymlink == 0 || s.of(chat) != "ask" || text(t, target) != original {
		t.Errorf("%v, %v, stored %q", info.Mode(), err, s.of(chat))
	}
}

func TestAMadeChangeEndsWell(t *testing.T) {
	var out strings.Builder
	for _, one := range []struct {
		err  error
		code int
		said string
	}{{nil, 0, ""}, {madeAnyway("made, but"), 0, "made, but\n"}, {os.ErrNotExist, 1, "file does not exist\n"}} {
		out.Reset()
		if code := report(one.err, &out); code != one.code || out.String() != one.said {
			t.Errorf("%v: %d, %q", one.err, code, out.String())
		}
	}
}
