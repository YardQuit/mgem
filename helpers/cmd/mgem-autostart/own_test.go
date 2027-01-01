// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"cmp"
	"errors"
	"os"
	"os/exec"
	"path/filepath"
	"slices"
	"strconv"
	"strings"
	"syscall"
	"testing"

	"mgem/helpers/internal/desktop"
)

func TestWords(t *testing.T) {
	for line, want := range map[string][]string{
		`tuatara --daemon`:               {"tuatara", "--daemon"},
		"  a  b ":                        {"a", "b"},
		`é=b x`:                          {"é=b", "x"},
		`backup --to "/mnt/My disk"`:     {"backup", "--to", "/mnt/My disk"},
		`a 'b c' d\ e f"g h"'i'`:         {"a", "b c", "d e", "fg hi"},
		`a "" ''`:                        {"a", "", ""},
		`a "x\"y\\z\q\$"`:                {"a", `x"y\z\q$`},
		`a '$HOME|&&' "a|b;c" \; \$`:     {"a", "$HOME|&&", "a|b;c", ";", "$"},
		`a ~ ~/x ~/'My disk' a~ x#`:      {"a", "~", "~/x", "~/My disk", "a~", "x#"},
		`~/bin/x --y='*' "?" \*`:         {"~/bin/x", "--y=*", "?", "*"},
		`env A=b x --c=d`:                {"env", "A=b", "x", "--c=d"},
		`sh -c 'a | b && echo "$HOME"'`:  {"sh", "-c", `a | b && echo "$HOME"`},
		`a https://x.y/z%20 100% %f é ø`: {"a", "https://x.y/z%20", "100%", "%f", "é", "ø"},
	} {
		if got, err := words(line); err != nil || !slices.Equal(got, want) {
			t.Errorf("%q: %q, %v, not %q", line, got, err, want)
		}
	}
	for line, why := range map[string]string{
		``:                        "no command",
		`   `:                     "no command",
		`""`:                      "no command",
		`a | b`:                   "| needs a shell",
		`a && b`:                  "& needs a shell",
		`a &`:                     "& needs a shell",
		`a; b`:                    "; needs a shell",
		`a > log`:                 "> needs a shell",
		`a < in`:                  "< needs a shell",
		`(a)`:                     "( needs a shell",
		`a $HOME`:                 "$ is not understood",
		`a "$HOME"`:               "$ is not understood",
		"a `id`":                  "` is not understood",
		`a *.txt`:                 "* means something",
		`a x?`:                    "? means something",
		`a [ab]`:                  "[ means something",
		`a {b,c}`:                 "{ means something",
		`a # note`:                "# means something",
		`a ~root`:                 "Only ~/",
		`a ~"/x"`:                 "Only ~/",
		`a --to=~/x`:              "after =",
		`a '~/x'`:                 "in quotes",
		`a "~"`:                   "in quotes",
		`a \~/x`:                  "in quotes",
		`A=b prog`:                "Begin with env",
		`a "b`:                    `" is not closed`,
		`a 'b`:                    "' is not closed",
		`a b\`:                    "backslash",
		"a\nb":                    "line break",
		" \ta  b":                 "a tab",
		"a 'b\tc'":                "a tab",
		"a\\\tb":                  "a tab",
		"a b\u200bc":              "cannot be seen",
		"a \u2800":                "cannot be seen",
		"a \u3164":                "cannot be seen",
		"a 'b\rc'":                "line break",
		"a \x00":                  "line break",
		"a \u2028":                "line break",
		"a \u202eb":               "line break",
		strings.Repeat("a", 4001): "too long",
	} {
		if got, err := words(line); err == nil || !strings.Contains(err.Error(), why) {
			t.Errorf("%q: %q, %v, not %q", line, got, err, why)
		}
	}
}

// odd has words that quoting has to get right.
var odd = []string{"with space", `dq"uote`, "sq'uote", `both'"`, `back\slash`, `two\\slash`, `end\`, `\n`, `\x41`,
	"%", "%h", "100%%", "%U", ";", "a;b", "|", "&&", "*", "?", "[a]", "{b,c}", "#x", "!x", "@x", ":x", "-x",
	"--a=b c", "x=~/y", "a~b", "<>()", " lead ", "", "é ø", "~", "~/x", "~/My disk", "~/it's"}

func TestTypedGivesTheWordsBack(t *testing.T) {
	all := append([]string{"prog", "$HOME", "`id`", `a\$b`}, odd...)
	line, ok := typed(all)
	if !ok {
		t.Fatal("not typed")
	}
	if got, err := words(line); err != nil || !slices.Equal(got, all) {
		t.Errorf("%q gives %q, %v, not %q", line, got, err, all)
	}
	for _, one := range []string{"a\nb", "a\tb", "a\u202eb"} {
		if line, ok := typed([]string{"prog", one}); ok {
			t.Errorf("%q is typed as %q", one, line)
		}
	}
}

// started returns the words that systemd's generator writes in the unit of a value of Exec.
func started(t *testing.T, f folders, value string) []string {
	t.Helper()
	return startedFile(t, f, "[Desktop Entry]\nType=Application\nExec="+value+"\n")
}

// startedFile does that for the whole text of a file.
func startedFile(t *testing.T, f folders, content string) []string {
	t.Helper()
	root := t.TempDir()
	put(t, filepath.Join(root, "autostart", "x.desktop"), strings.TrimSuffix(content, "\n"))
	units := filepath.Join(root, "units")
	os.Mkdir(units, 0o700)
	command := exec.Command(f.generator, units, units, units)
	command.Env = append(slices.Clone(f.environment), "XDG_CONFIG_HOME="+root, "XDG_CONFIG_DIRS=/nowhere")
	if out, err := command.CombinedOutput(); err != nil {
		t.Fatal(err, string(out))
	}
	data, err := os.ReadFile(filepath.Join(units, "app-x@autostart.service"))
	if err != nil {
		t.Fatalf("%q: no unit", content)
	}
	_, line, _ := strings.Cut(string(data), "\nExecStart=:")
	line, _, _ = strings.Cut(line, "\n")
	var found []string
	for line != "" {
		word := ""
		if quoted, err := strconv.QuotedPrefix(line); err == nil && line[0] == '"' {
			word, _ = strconv.Unquote(quoted)
			line = line[len(quoted):]
		} else {
			word, line, _ = strings.Cut(line, " ")
		}
		found = append(found, strings.ReplaceAll(word, "%%", "%"))
		line = strings.TrimPrefix(line, " ")
	}
	return found
}

// What is written is what systemd runs, and what is read of a file is that too.
func TestExecAsSystemdTakesIt(t *testing.T) {
	f, root := made(t)
	// The home folder is where systemd puts it in place of "~".
	atHome := func(all []string) []string {
		var got []string
		for _, one := range all {
			if home(one) {
				one = root + one[1:]
			}
			got = append(got, one)
		}
		return got
	}
	for _, one := range odd {
		all := []string{"/usr/bin/true", one, "END"}
		value, err := execValue(all)
		if err != nil {
			t.Errorf("%q: %v", one, err)
			continue
		}
		if got := started(t, f, value); !slices.Equal(got, atHome(all)) {
			t.Errorf("%q as %s: systemd runs %q", one, value, got)
		}
		if got := execWords(desktop.Parse(desktop.Group + "\nExec=" + value + "\n").Value("Exec")); !slices.Equal(got, all) {
			t.Errorf("%q as %s: read as %q", one, value, got)
		}
	}
	// Values that others write.
	for _, value := range []string{`true %f %F %u %U %d %D %n %N %i %c %k %v %m END`, `true --x=%f a%cb "%c" %x %% END`,
		`true a\\qb END`, `true "a" b"c d"e 'f g' END`, "  true\\ttabbed   END", `true a\sb END`, `true "a\\\\"b" END`} {
		read := execWords(desktop.Parse(desktop.Group + "\nExec=" + value + "\n").Value("Exec"))
		want := started(t, f, value)
		read[0], want[0] = "true", "true"
		if !slices.Equal(atHome(read), want) {
			t.Errorf("%s: read as %q, and systemd runs %q", value, read, want)
		}
	}
	for _, one := range []string{"$HOME", "a`b"} {
		if value, err := execValue([]string{"true", one}); err == nil {
			t.Errorf("%q is written as %s", one, value)
		}
		// Why: systemd gets it with a backslash.
		if got := started(t, f, `true "`+one+`" END`); !strings.Contains(got[1], `\`) {
			t.Errorf("%q comes through now, and need not be refused: %q", one, got)
		}
	}
}

// program puts a program that can be run at path.
func program(t *testing.T, path string) string {
	t.Helper()
	put(t, path, "#!/bin/sh")
	if err := os.Chmod(path, 0o755); err != nil {
		t.Fatal(err)
	}
	return path
}

func entry(t *testing.T, f folders, title string) shownProgram {
	t.Helper()
	for _, one := range list(t, f) {
		if one.Title == title {
			return one
		}
	}
	t.Fatalf("%q is not listed: %+v", title, list(t, f))
	return shownProgram{}
}

// seen returns the name and the command that the list has of a file, or nothing of one that it
// has not.
func seen(t *testing.T, f folders, file string) (string, string) {
	t.Helper()
	for _, one := range list(t, f) {
		if one.Name == file {
			return one.Title, cmp.Or(one.Line, one.Command)
		}
	}
	return "", ""
}

// changeSeen and deleteSeen change and delete what is listed as it is now.
func changeSeen(t *testing.T, f folders, file, name, line string) error {
	t.Helper()
	title, command := seen(t, f, file)
	return f.change(file, title, command, name, line)
}

func deleteSeen(t *testing.T, f folders, file string) error {
	t.Helper()
	title, command := seen(t, f, file)
	return f.delete(file, title, command)
}

func own(f folders, name string) string { return filepath.Join(f.autostart[0], name) }

// files returns the names in the person's folder.
func files(f folders) []string {
	var names []string
	entries, _ := os.ReadDir(f.autostart[0])
	for _, one := range entries {
		names = append(names, one.Name())
	}
	return names
}

func TestAddCommand(t *testing.T) {
	f, root := made(t)
	if err := f.addCommand("  My daemon ", `sh --daemon "/mnt/My disk"`); err != nil {
		t.Fatal(err)
	}
	want := "[Desktop Entry]\nType=Application\nName=My daemon\nExec=sh --daemon \"/mnt/My disk\"\n"
	if got := text(t, own(f, "mgem_command_my_daemon.desktop")); got != want {
		t.Errorf("the file is\n%s", got)
	}
	one := entry(t, f, "My daemon")
	if !one.On || !one.Own || one.Lost != "" || one.Line != "sh --daemon '/mnt/My disk'" {
		t.Errorf("listed as %+v", one)
	}
	// Names that make the same file, one of a hidden file and of an installed program, and one with no letter
	// of a file's.
	for _, name := range []string{"My-daemon", ".hidden", "org.mgem.Chat.desktop", "Ünï ☂"} {
		if err := f.addCommand(name, "true"); err != nil {
			t.Errorf("%q: %v", name, err)
		}
	}
	if got := files(f); !slices.Equal(got, []string{"mgem_command_hidden.desktop", "mgem_command_my_daemon.desktop",
		"mgem_command_my_daemon_2.desktop", "mgem_command_n.desktop", "mgem_command_org_mgem_chat_desktop.desktop"}) {
		t.Errorf("files %q", got)
	}
	// A file that the computer has under the same name, also one without the ending, is not covered.
	put(t, filepath.Join(root, "system", "mgem_command_taken"), "x")
	if got := f.newFile("Taken"); got != "mgem_command_taken_2.desktop" {
		t.Errorf("new file %q", got)
	}
	if got := f.newFile(strings.Repeat("long ", 30)); len(got) > 70 {
		t.Errorf("a long file name %q", got)
	}
}

func TestAddCommandRefuses(t *testing.T) {
	f, root := made(t)
	program(t, filepath.Join(root, "plain"))
	put(t, filepath.Join(root, "data"), "x")
	write(t, filepath.Join(root, "system", "there.desktop"), "There")
	for _, one := range []struct{ name, line, why string }{
		{"", "true", "no name"},
		{"   ", "true", "no name"},
		{"a\nExec=evil", "true", "line break"},
		{"a\tb", "true", "line break"},
		{"a\u2029b", "true", "line break"},
		{"a\u202eb", "true", "line break"},
		{"a\x7fb", "true", "line break"},
		{strings.Repeat("n", 101), "true", "too long"},
		{"THERE", "true", "called THERE already"},
		{"x", "true\nExec=evil", "line break"},
		{"x", "no-such-program", "no-such-program was not found"},
		{"x", "-x", "-x was not found"},
		{"x", "--help", "--help was not found"},
		{"x", "source x", "source was not found"},
		{"x", "./plain", "not a whole path"},
		{"x", "sub/plain", "not a whole path"},
		{"x", root + "/data", "no program"},
		{"x", root, "no program"},
		{"x", "~/data", "no program"},
		{"x", "true $HOME", "not understood"},
		{"x", "true '$HOME'", "does not get through"},
		{"x", "true | true", "needs a shell"},
	} {
		if err := f.addCommand(one.name, one.line); err == nil || !strings.Contains(err.Error(), one.why) {
			t.Errorf("%q, %q: %v, not %q", one.name, one.line, err, one.why)
		}
	}
	if got := files(f); len(got) > 0 {
		t.Errorf("written: %q", got)
	}
}

// A program whose folder only the login has in PATH is written by its whole path, and one in the
// home folder too.
func TestAddCommandPrograms(t *testing.T) {
	f, root := made(t)
	login := filepath.Join(root, "login bin")
	program(t, filepath.Join(login, "unseen"))
	program(t, filepath.Join(root, "bin", "mine"))
	t.Setenv("PATH", "/usr/bin:"+login)
	for name, one := range map[string]struct{ line, exec string }{
		"one":   {"unseen -a", `"` + login + `/unseen" -a`},
		"two":   {"~/bin/mine ~/x", root + "/bin/mine ~/x"},
		"three": {"env A=1 true", "env A=1 true"},
		"four":  {root + "/bin/mine", root + "/bin/mine"},
	} {
		if err := f.addCommand(name, one.line); err != nil {
			t.Errorf("%q: %v", one.line, err)
			continue
		}
		if got := text(t, own(f, "mgem_command_"+name+".desktop")); !strings.Contains(got, "\nExec="+one.exec+"\n") {
			t.Errorf("%q is written as\n%s", one.line, got)
		}
		if got := entry(t, f, name); got.Lost != "" {
			t.Errorf("%q does not start", one.line)
		}
	}
}

// What systemd would not start after all is not written: its generator looks for the program before it reads "%%".
func TestACommandThatWouldNotStartIsNotWritten(t *testing.T) {
	f, root := made(t)
	odd := program(t, filepath.Join(root, "100%", "tool"))
	original := write(t, own(f, "a.desktop"), "A")
	for _, err := range []error{f.addCommand("x", odd), changeSeen(t, f, "a.desktop", "A", "'"+odd+"'")} {
		if err == nil || !strings.Contains(err.Error(), "cannot be started") {
			t.Errorf("%v", err)
		}
	}
	if got := files(f); !slices.Equal(got, []string{"a.desktop"}) || text(t, own(f, "a.desktop")) != original {
		t.Errorf("files %q, a is\n%s", got, text(t, own(f, "a.desktop")))
	}
}

// A name is shown as it was typed.
func TestNamesComeBack(t *testing.T) {
	f, _ := made(t)
	for _, name := range []string{`a\sb\\c`, "x=y", "# not a comment", "[Desktop Entry]"} {
		if err := f.addCommand(name, "true"); err != nil {
			t.Fatal(err)
		}
		entry(t, f, name)
	}
}

const full = `# mine
[Desktop Entry]
Type=Application
Name=Chat
Name[sv]=Prat
Icon=internet-chat
# why
Exec=true --start %U
X-Own-Key=kept

[Desktop Action new]
Name=New
Exec=false
`

func TestChange(t *testing.T) {
	f, _ := made(t)
	put(t, own(f, "chat.desktop"), strings.TrimSuffix(full, "\n"))
	one := entry(t, f, "Chat")
	if !one.Own || one.Line != "true --start" {
		t.Errorf("listed as %+v", one)
	}
	before, _ := os.Stat(own(f, "chat.desktop"))
	// Nothing changed in the box: not a byte, and not written anew.
	if err := changeSeen(t, f, "chat.desktop", one.Title, one.Line); err != nil {
		t.Fatal(err)
	}
	after, _ := os.Stat(own(f, "chat.desktop"))
	if got := text(t, own(f, "chat.desktop")); got != full || !os.SameFile(before, after) {
		t.Errorf("unchanged, the file is\n%s", got)
	}
	if err := changeSeen(t, f, "chat.desktop", "Chat", "true --daemon"); err != nil {
		t.Fatal(err)
	}
	want := strings.Replace(full, "Exec=true --start %U", "Exec=true --daemon", 1)
	if got := text(t, own(f, "chat.desktop")); got != want {
		t.Errorf("with a new command the file is\n%s", got)
	}
	if err := changeSeen(t, f, "chat.desktop", `New \ name`, "true --daemon"); err != nil {
		t.Fatal(err)
	}
	want = strings.Replace(want, "Name=Chat", `Name=New \\ name`, 1)
	if got := text(t, own(f, "chat.desktop")); got != want {
		t.Errorf("with a new name the file is\n%s", got)
	}
}

// The name that is changed is the one that is shown, which can be that of the person's language.
func TestChangeOfTheNameInTheLanguage(t *testing.T) {
	f, _ := made(t)
	f.language = "sv_SE.UTF-8"
	put(t, own(f, "chat.desktop"), strings.TrimSuffix(full, "\n"))
	one := entry(t, f, "Prat")
	if err := changeSeen(t, f, "chat.desktop", "Snack", one.Line); err != nil {
		t.Fatal(err)
	}
	if got := text(t, own(f, "chat.desktop")); got != strings.Replace(full, "Name[sv]=Prat", "Name[sv]=Snack", 1) {
		t.Errorf("the file is\n%s", got)
	}
	entry(t, f, "Snack")
}

func TestLocalized(t *testing.T) {
	e := desktop.Parse("[Desktop Entry]\nName=a\nName[sr]=b\nName[sr_YU]=c\nName[sr@Latn]=d\n")
	for locale, want := range map[string]string{"": "Name", "C": "Name", "de_DE.UTF-8": "Name", "sr": "Name[sr]",
		"sr_RS.UTF-8": "Name[sr]", "sr_YU": "Name[sr_YU]", "sr_RS.UTF-8@Latn": "Name[sr@Latn]"} {
		if got := e.Localized("Name", locale); got != want {
			t.Errorf("%q: %q, not %q", locale, got, want)
		}
	}
}

func TestChangeLeavesOffOff(t *testing.T) {
	f, _ := made(t)
	write(t, own(f, "a.desktop"), "A")
	if err := f.off("a.desktop"); err != nil {
		t.Fatal(err)
	}
	if err := changeSeen(t, f, "a.desktop", "B", "true -b"); err != nil {
		t.Fatal(err)
	}
	want := "[Desktop Entry]\nHidden=true\nType=Application\nName=B\nExec=true -b\n"
	if got := text(t, own(f, "a.desktop")); got != want {
		t.Errorf("the file is\n%s", got)
	}
	if got := state(t, f); !slices.Equal(got, []string{"a:off"}) {
		t.Errorf("state %q", got)
	}
}

func TestChangeOfALink(t *testing.T) {
	f, root := made(t)
	target := filepath.Join(root, "dotfiles", "a.desktop")
	original := write(t, target, "A")
	os.MkdirAll(f.autostart[0], 0o700)
	if err := os.Symlink(target, own(f, "a.desktop")); err != nil {
		t.Fatal(err)
	}
	if err := changeSeen(t, f, "a.desktop", "A", "true -b"); err != nil {
		t.Fatal(err)
	}
	info, err := os.Lstat(own(f, "a.desktop"))
	if err != nil || !info.Mode().IsRegular() || text(t, target) != original {
		t.Errorf("the link: %v, what it led to:\n%s", info.Mode(), text(t, target))
	}
	if got := entry(t, f, "A"); got.Line != "true -b" {
		t.Errorf("line %q", got.Line)
	}
}

// TryExec stays with its program, and goes with it.
func TestChangeAndTryExec(t *testing.T) {
	f, _ := made(t)
	for _, one := range []struct {
		line string
		kept bool
	}{{"true -b", true}, {"sh -c true", false}} {
		put(t, own(f, "a.desktop"), "[Desktop Entry]", "Type=Application", "Name=A", "Exec=true", "TryExec=true")
		if err := changeSeen(t, f, "a.desktop", "A", one.line); err != nil {
			t.Fatal(err)
		}
		if got := text(t, own(f, "a.desktop")); strings.Contains(got, "TryExec=true") != one.kept {
			t.Errorf("%s:\n%s", one.line, got)
		}
	}
}

func TestChangeRefuses(t *testing.T) {
	f, root := made(t)
	original := write(t, own(f, "a.desktop"), "A")
	write(t, own(f, "b.desktop"), "B")
	for _, one := range []struct{ name, line, why string }{
		{"", "sh -c true", "no name"},
		{"b", "sh -c true", "called b already"},
		{"x\ny", "sh -c true", "line break"},
		{"A", "no-such-program", "not found"},
		{"A", "true | true", "needs a shell"},
		{"A", "", "no command"},
	} {
		if err := changeSeen(t, f, "a.desktop", one.name, one.line); err == nil || !strings.Contains(err.Error(), one.why) {
			t.Errorf("%q, %q: %v, not %q", one.name, one.line, err, one.why)
		}
	}
	// Another case of its own name is no other line.
	if got := text(t, own(f, "a.desktop")); got != original {
		t.Errorf("the file is\n%s", got)
	}
	if err := changeSeen(t, f, "a.desktop", "a", "sh -c true"); err != nil {
		t.Errorf("%v", err)
	}
	computers := write(t, filepath.Join(root, "system", "c.desktop"), "C")
	for _, given := range []string{"c.desktop", "no.desktop", "../system/c.desktop", "/..%2Fsystem%2Fc.desktop"} {
		if err := changeSeen(t, f, given, "X", "true"); err == nil {
			t.Errorf("%q is changed", given)
		}
	}
	if got := text(t, filepath.Join(root, "system", "c.desktop")); got != computers {
		t.Errorf("the computer's file is\n%s", got)
	}
}

// A command that cannot be typed is shown as it stands, and stays while only the name is changed.
func TestACommandThatCannotBeTyped(t *testing.T) {
	f, _ := made(t)
	const value = `sh -c "a\\nb" $X`
	put(t, own(f, "a.desktop"), "[Desktop Entry]", "Type=Application", "Name=A", "Exec="+value)
	one := entry(t, f, "A")
	if err := changeSeen(t, f, "a.desktop", "B", one.Line); err != nil {
		t.Fatal(err)
	}
	if got := text(t, own(f, "a.desktop")); !strings.Contains(got, "\nExec="+value+"\n") {
		t.Errorf("the file is\n%s", got)
	}
}

// Only what is the person's own, with nothing of the same name in the computer's folders.
func TestWhatIsOwn(t *testing.T) {
	f, root := made(t)
	write(t, own(f, "mine.desktop"), "Mine")
	write(t, own(f, "mine-off.desktop"), "Mine off", "Hidden=true")
	write(t, filepath.Join(root, "system", "theirs.desktop"), "Theirs")
	write(t, filepath.Join(root, "system", "covered.desktop"), "Computer's")
	write(t, own(f, "covered.desktop"), "Covered")
	write(t, filepath.Join(root, "system", "switched.desktop"), "Switched")
	write(t, own(f, "switched.desktop"), "Switched", "Hidden=true")
	write(t, filepath.Join(root, "system", "ending.desktop"), "Computer's too")
	write(t, own(f, "ending"), "No ending")
	write(t, filepath.Join(root, "system", "bare"), "Bare")
	write(t, own(f, "bare.desktop"), "Bare too")
	var got []string
	for _, one := range list(t, f) {
		if one.Own {
			got = append(got, one.Title)
		} else if one.Line != "" {
			t.Errorf("%q has a line", one.Title)
		}
	}
	if !slices.Equal(got, []string{"Mine", "Mine off"}) {
		t.Errorf("own: %q", got)
	}
	before := files(f)
	for _, given := range []string{"theirs.desktop", "covered.desktop", "switched.desktop", "ending", "bare.desktop"} {
		if err := deleteSeen(t, f, given); err == nil {
			t.Errorf("%q is deleted", given)
		}
		if err := changeSeen(t, f, given, "X", "true"); err == nil {
			t.Errorf("%q is changed", given)
		}
	}
	if !slices.Equal(files(f), before) {
		t.Errorf("files %q", files(f))
	}
}

func TestDelete(t *testing.T) {
	f, root := made(t)
	write(t, own(f, "mine.desktop"), "Mine")
	write(t, own(f, "off.desktop"), "Off", "Hidden=true")
	target := filepath.Join(root, "dotfiles", "linked.desktop")
	original := write(t, target, "Linked")
	os.Symlink(target, own(f, "linked.desktop"))
	outside := write(t, filepath.Join(root, "outside.desktop"), "Outside")
	for _, given := range []string{"../outside.desktop", "/..%2Foutside.desktop", own(f, "mine.desktop"), "..", ""} {
		if err := deleteSeen(t, f, given); err == nil {
			t.Errorf("%q is deleted", given)
		}
	}
	for _, given := range []string{"mine.desktop", "off.desktop", "linked.desktop"} {
		if err := deleteSeen(t, f, given); err != nil {
			t.Errorf("%s: %v", given, err)
		}
	}
	if got := files(f); len(got) > 0 {
		t.Errorf("left: %q", got)
	}
	if text(t, target) != original || text(t, filepath.Join(root, "outside.desktop")) != outside {
		t.Error("something else was touched")
	}
}

func TestRemoveTakesFilesAndLinksOnly(t *testing.T) {
	root := t.TempDir()
	os.Mkdir(filepath.Join(root, "folder"), 0o700)
	syscall.Mkfifo(filepath.Join(root, "pipe"), 0o600)
	for _, name := range []string{"folder", "pipe"} {
		if err := remove(filepath.Join(root, name)); err == nil || !desktop.Exists(filepath.Join(root, name)) {
			t.Errorf("%s: %v", name, err)
		}
	}
	os.Symlink(filepath.Join(root, "folder"), filepath.Join(root, "link"))
	if err := remove(filepath.Join(root, "link")); err != nil || !desktop.Exists(filepath.Join(root, "folder")) {
		t.Errorf("a link to a folder: %v", err)
	}
}

func TestDeleteOfAFlatpakHasItAsk(t *testing.T) {
	for before, want := range map[string]string{"": "ask", "yes": "ask", "ask": "ask", "no": "no"} {
		f, _ := made(t)
		values := map[string]string{}
		if before != "" {
			values[chat] = before
		}
		s := keep(t, values)
		flatpak(t, f, chat)
		if err := deleteSeen(t, f, chat+".desktop"); err != nil {
			t.Fatal(err)
		}
		if got := s.of(chat); got != want || len(files(f)) > 0 {
			t.Errorf("%q: stored %q, files %q", before, got, files(f))
		}
	}
}

func TestDeleteWithoutTheStore(t *testing.T) {
	f, _ := made(t)
	keep(t, map[string]string{chat: "yes"}, "SetPermission")
	flatpak(t, f, chat)
	err := deleteSeen(t, f, chat+".desktop")
	if err == nil || !strings.Contains(err.Error(), "Chat is deleted, but may add itself again") || len(files(f)) > 0 {
		t.Errorf("%v, files %q", err, files(f))
	}
}

// A changed Flatpak stays the program that it was.
func TestChangeOfAFlatpak(t *testing.T) {
	f, _ := made(t)
	s := keep(t, map[string]string{})
	path := own(f, chat+".desktop")
	put(t, path, "[Desktop Entry]", "Type=Application", "Name=Chat", "Exec=true run "+chat, "X-Flatpak="+chat)
	if err := changeSeen(t, f, chat+".desktop", "Chat", "true run "+chat+" --background"); err != nil {
		t.Fatal(err)
	}
	if err := f.off(chat + ".desktop"); err != nil {
		t.Fatal(err)
	}
	if got := s.of(chat); got != "ask" || !strings.Contains(text(t, path), "X-Flatpak="+chat) {
		t.Errorf("stored %q, the file is\n%s", got, text(t, path))
	}
}

// A change of a Flatpak has it ask, so that its file is not written anew, and on leaves it so.
func TestAChangedFlatpakAsks(t *testing.T) {
	for _, before := range []string{"", "yes", "ask", "no"} {
		for _, order := range []string{"change off on", "off change on", "off on change off on",
			"change off on off on", "off change off on", "change on off change on off on"} {
			f, _ := made(t)
			values := map[string]string{}
			if before != "" {
				values[chat] = before
			}
			s := keep(t, values)
			path, original := flatpak(t, f, chat)
			name := "Chat"
			for _, step := range strings.Fields(order) {
				var err error
				switch step {
				case "off":
					err = f.off(chat + ".desktop")
				case "on":
					err = f.on(chat + ".desktop")
				case "change":
					if err := changeSeen(t, f, chat+".desktop", name, "sh -c true"); err != nil {
						t.Fatal(err)
					}
					if got := text(t, path); strings.Contains(got, changedMark) {
						break
					}
					name = map[string]string{"Chat": "Talk", "Talk": "Chat"}[name]
					err = changeSeen(t, f, chat+".desktop", name, "sh -c true")
				}
				if err != nil {
					t.Fatalf("%q, %q: %v", before, order, err)
				}
			}
			// "no" stays until on, which is to allow it.
			want := "ask"
			if got := s.of(chat); got != want {
				t.Errorf("%q, %q: stored %q", before, order, got)
			}
			if got := entry(t, f, name); !got.On {
				t.Errorf("%q, %q: off", before, order)
			}
			_ = original
		}
	}
}

// A leave that is set by hand after a change is taken back to "ask" by off and on.
func TestNoAfterAChange(t *testing.T) {
	f, _ := made(t)
	s := keep(t, map[string]string{})
	flatpak(t, f, chat)
	if err := changeSeen(t, f, chat+".desktop", "Talk", "sh -c true"); err != nil {
		t.Fatal(err)
	}
	for _, value := range []string{"no", "no", "yes", "yes"} {
		s.put(chat, value)
		if err := f.off(chat + ".desktop"); err != nil {
			t.Fatal(err)
		}
		if err := f.on(chat + ".desktop"); err != nil {
			t.Fatal(err)
		}
		if got := s.of(chat); got != "ask" {
			t.Errorf("%q: stored %q", value, got)
		}
	}
}

// Nothing changed in the box leaves the file and the leave.
func TestAFlatpakThatIsNotChanged(t *testing.T) {
	f, _ := made(t)
	s := keep(t, map[string]string{chat: "yes"})
	path, original := flatpak(t, f, chat)
	one := entry(t, f, "Chat")
	if err := changeSeen(t, f, chat+".desktop", one.Title, one.Line); err != nil {
		t.Fatal(err)
	}
	if got := s.of(chat); got != "yes" || text(t, path) != original {
		t.Errorf("stored %q, the file is\n%s", got, text(t, path))
	}
}

// The leave is taken before the file is touched, so that a helper that is killed in between
// leaves none behind.
func TestLeaveIsTakenFirst(t *testing.T) {
	for _, step := range []string{"change", "delete"} {
		f, _ := made(t)
		s := keep(t, map[string]string{chat: "yes"})
		path, original := flatpak(t, f, chat)
		var then []string
		s.onSet(func() { then = append(then, text(t, path)) })
		var err error
		if step == "change" {
			err = changeSeen(t, f, chat+".desktop", "Talk", "sh -c true")
		} else {
			err = deleteSeen(t, f, chat+".desktop")
		}
		if err != nil {
			t.Fatal(err)
		}
		if len(then) != 1 || then[0] != original {
			t.Errorf("%s: as the leave was stored the file was %q", step, then)
		}
	}
}

func TestAChangeWithoutTheStoreIsMade(t *testing.T) {
	f, _ := made(t)
	keep(t, map[string]string{chat: "yes"}, "SetPermission")
	path, _ := flatpak(t, f, chat)
	err := changeSeen(t, f, chat+".desktop", "Talk", "true")
	var said madeAnyway
	if !errors.As(err, &said) || !strings.Contains(err.Error(), "Talk is changed, but may be written anew") {
		t.Errorf("%v", err)
	}
	if got := text(t, path); !strings.Contains(got, "\nName=Talk\n") || strings.HasPrefix(got, storedAsk) {
		t.Errorf("the file is\n%s", got)
	}
}

// What systemd makes of keys that say how a program is started.
func TestChangeKeepsKeysThatSystemdPassesBy(t *testing.T) {
	f, _ := made(t)
	write(t, own(f, "a.desktop"), "A", "DBusActivatable=true", "X-systemd-skip=false")
	if err := changeSeen(t, f, "a.desktop", "A", "true -b"); err != nil {
		t.Fatal(err)
	}
	got := text(t, own(f, "a.desktop"))
	if !strings.Contains(got, "DBusActivatable=true\nX-systemd-skip=false\n") {
		t.Errorf("the file is\n%s", got)
	}
	// The generator runs Exec all the same.
	if run := started(t, f, "true -b"); !slices.Equal(run[1:], []string{"-b"}) {
		t.Errorf("%q", run)
	}
}

func TestArguments(t *testing.T) {
	f, _ := made(t)
	var out strings.Builder
	if err := run([]string{"add-command", "-n", "true -x"}, f, &out); err != nil {
		t.Fatal(err)
	}
	if err := run([]string{"change", "mgem_command_n.desktop", "-n", "true -x", "-m", "true -y"}, f, &out); err != nil {
		t.Fatal(err)
	}
	if got := entry(t, f, "-m"); got.Line != "true -y" {
		t.Errorf("%+v", got)
	}
	if err := run([]string{"delete", "mgem_command_n.desktop", "-m", "true -y"}, f, &out); err != nil || len(files(f)) > 0 {
		t.Errorf("%v", err)
	}
	for _, one := range [][]string{{"add-command", "x"}, {"change", "x", "y", "z"}, {"delete", "x"}} {
		if err := run(one, f, &out); err == nil || !strings.HasPrefix(err.Error(), "usage:") {
			t.Errorf("%q: %v", one, err)
		}
	}
}
