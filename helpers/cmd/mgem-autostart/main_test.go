// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"bytes"
	"encoding/json"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"syscall"
	"testing"
)

// made sets up a person's folder, the computer's and the installed programs.
func made(t *testing.T) (folders, string) {
	t.Helper()
	root := t.TempDir()
	t.Setenv("PATH", "/usr/bin:/bin")
	f := folders{
		autostart:    []string{filepath.Join(root, "own"), filepath.Join(root, "system")},
		applications: []string{filepath.Join(root, "apps-own"), filepath.Join(root, "apps")},
		desktops:     []string{"MGEM", "Hyprland"},
	}
	return f, root
}

func put(t *testing.T, path string, lines ...string) string {
	t.Helper()
	text := strings.Join(lines, "\n") + "\n"
	if err := os.MkdirAll(filepath.Dir(path), 0o700); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(path, []byte(text), 0o644); err != nil {
		t.Fatal(err)
	}
	return text
}

// write writes an autostart file of a program that is there, with more lines.
func write(t *testing.T, path, name string, more ...string) string {
	t.Helper()
	lines := []string{"[Desktop Entry]", "Type=Application", "Name=" + name, "Exec=sh -c true"}
	return put(t, path, append(lines, more...)...)
}

func text(t *testing.T, path string) string {
	t.Helper()
	data, err := os.ReadFile(path)
	if err != nil {
		return "no file"
	}
	return string(data)
}

// state is what is listed, as "name:on" and "name:off".
func state(f folders) []string {
	var found []string
	for _, one := range f.list() {
		on := ":off"
		if one.On {
			on = ":on"
		}
		found = append(found, strings.TrimSuffix(one.Name, ".desktop")+on)
	}
	slices.Sort(found)
	return found
}

func want(t *testing.T, f folders, listed ...string) {
	t.Helper()
	if got := state(f); !slices.Equal(got, listed) {
		t.Errorf("listed: %q, not %q", got, listed)
	}
}

func TestWhatStarts(t *testing.T) {
	f, root := made(t)
	system := func(name string, more ...string) {
		write(t, filepath.Join(root, "system", name+".desktop"), name, more...)
	}
	system("plain")
	system("not-kde", "NotShowIn=KDE;")
	system("for-hyprland", "OnlyShowIn=KDE;Hyprland;")
	system("try", "TryExec=sh")
	system("quoted")
	put(t, filepath.Join(root, "system", "quoted.desktop"), "[Desktop Entry]",
		"Type=Application", "Exec=\"/bin/sh\" -c true")
	system("kde", "OnlyShowIn=KDE;")
	system("gnome", "OnlyShowIn=GNOME;Unity;")
	system("not-here", "NotShowIn=MGEM;")
	system("skip", "X-systemd-skip=true")
	system("kept-off", "Hidden=true")
	system("broken-answer", "Hidden=maybe")
	system("no-try", "TryExec=no-such-program")
	put(t, filepath.Join(root, "system", "no-program.desktop"), "[Desktop Entry]",
		"Type=Application", "Exec=no-such-program")
	put(t, filepath.Join(root, "system", "no-exec.desktop"), "[Desktop Entry]", "Type=Application")
	put(t, filepath.Join(root, "system", "link.desktop"), "[Desktop Entry]", "Type=Link", "Exec=sh")
	put(t, filepath.Join(root, "system", "elsewhere.desktop"), "[Desktop Action x]", "Type=Application", "Exec=sh")
	want(t, f, "for-hyprland:on", "not-kde:on", "plain:on", "quoted:on", "try:on")

	// The person's file decides, also over a name without .desktop.
	write(t, filepath.Join(root, "own", "plain.desktop"), "Own", "Hidden=true")
	write(t, filepath.Join(root, "own", "kde.desktop"), "Now here")
	write(t, filepath.Join(root, "own", "try"), "No suffix", "OnlyShowIn=KDE;")
	want(t, f, "for-hyprland:on", "kde:on", "not-kde:on", "plain:off", "quoted:on")
}

func TestOffAndOn(t *testing.T) {
	for name, given := range map[string][]string{
		"as a program adds it": {"[Desktop Entry]", "Name=Vault", "Type=Application", "Exec=sh --silent", ""},
		"with more in it": {"# mine", "", "[Desktop Entry]", "Type = Application", "Name=V", "Name[sv]=W", "Exec=sh",
			"X-Own=1", "", "[Desktop Action new]", "Exec=sh new", "Hidden=false"},
		"first without a group": {"", "[Desktop Entry]", "Type=Application", "Exec=sh"},
	} {
		t.Run(name, func(t *testing.T) {
			f, root := made(t)
			path := filepath.Join(root, "own", "a.desktop")
			before := put(t, path, given...)
			if err := f.off("a.desktop"); err != nil {
				t.Fatal(err)
			}
			want(t, f, "a:off")
			if off := text(t, path); strings.Replace(off, "Hidden=true\n", "", 1) != before {
				t.Errorf("more than one line was changed: %q", off)
			}
			// Asked twice is as once.
			if err := f.off("a.desktop"); err != nil {
				t.Fatal(err)
			}
			if err := f.on("a.desktop"); err != nil {
				t.Fatal(err)
			}
			want(t, f, "a:on")
			if after := text(t, path); after != before {
				t.Errorf("not as before: %q, not %q", after, before)
			}
			if info, _ := os.Stat(path); info.Mode().Perm() != 0o644 {
				t.Errorf("the mode became %v", info.Mode())
			}
		})
	}
}

func TestHiddenFalse(t *testing.T) {
	f, root := made(t)
	path := filepath.Join(root, "own", "a.desktop")
	write(t, path, "A", "Hidden=false", "X-Own=1")
	if err := f.off("a.desktop"); err != nil {
		t.Fatal(err)
	}
	// One line says it, not two that differ.
	if got := text(t, path); strings.Count(got, "Hidden=") != 1 || !strings.Contains(got, "Hidden=true\nX-Own=1\n") {
		t.Errorf("%q", got)
	}
	want(t, f, "a:off")
}

func TestOfTheComputer(t *testing.T) {
	f, root := made(t)
	system, own := filepath.Join(root, "system", "a.desktop"), filepath.Join(root, "own", "a.desktop")
	before := write(t, system, "Agent", "Icon=x", "OnlyShowIn=Hyprland;")
	if err := f.off("a.desktop"); err != nil {
		t.Fatal(err)
	}
	want(t, f, "a:off")
	if got := text(t, own); !strings.Contains(got, "Hidden=true\n") || strings.Contains(got, "Exec=") {
		t.Errorf("the file of one's own: %q", got)
	}
	if list := f.list(); list[0].Title != "Agent" || list[0].Command != "sh -c true" || list[0].Icon != "x" {
		t.Errorf("told of by the computer's file: %+v", list[0])
	}
	if err := f.on("a.desktop"); err != nil {
		t.Fatal(err)
	}
	want(t, f, "a:on")
	if got := text(t, own); got != "no file" {
		t.Errorf("left behind: %q", got)
	}
	if got := text(t, system); got != before {
		t.Errorf("the computer's file was touched: %q", got)
	}
}

// As other desktops switch off: a copy of the whole file.
func TestCopyOfAnotherDesktop(t *testing.T) {
	for name, kept := range map[string]bool{"a copy": false, "a copy with changes": true} {
		t.Run(name, func(t *testing.T) {
			f, root := made(t)
			own := filepath.Join(root, "own", "a.desktop")
			write(t, filepath.Join(root, "system", "a.desktop"), "Agent")
			more := []string{"Hidden=true"}
			if kept {
				more = append(more, "X-Delay=5")
			}
			write(t, own, "Agent", more...)
			if err := f.on("a.desktop"); err != nil {
				t.Fatal(err)
			}
			want(t, f, "a:on")
			if got := text(t, own); kept != strings.Contains(got, "X-Delay=5") || kept == (got == "no file") {
				t.Errorf("%q", got)
			}
		})
	}
}

func TestLink(t *testing.T) {
	f, root := made(t)
	target := filepath.Join(root, "apps", "a.desktop")
	before := write(t, target, "Linked")
	own := filepath.Join(root, "own", "a.desktop")
	os.MkdirAll(filepath.Dir(own), 0o700)
	if err := os.Symlink(target, own); err != nil {
		t.Fatal(err)
	}
	if err := f.off("a.desktop"); err != nil {
		t.Fatal(err)
	}
	want(t, f, "a:off")
	if text(t, target) != before {
		t.Error("written through the link")
	}
	if err := f.on("a.desktop"); err != nil {
		t.Fatal(err)
	}
	if led, err := os.Readlink(own); err != nil || led != target {
		t.Errorf("the link did not come back: %q %v", led, err)
	}
	// What was changed meanwhile is not thrown away for the link.
	f.off("a.desktop")
	changed := strings.Replace(text(t, own), "Name=Linked", "Name=Changed", 1)
	os.WriteFile(own, []byte(changed), 0o644)
	if err := f.on("a.desktop"); err != nil {
		t.Fatal(err)
	}
	if _, err := os.Readlink(own); err == nil || !strings.Contains(text(t, own), "Name=Changed") {
		t.Errorf("%q", text(t, own))
	}
}

func TestNothingIsOverwritten(t *testing.T) {
	f, root := made(t)
	write(t, filepath.Join(root, "system", "a.desktop"), "Agent")
	own := filepath.Join(root, "own", "a.desktop")
	os.MkdirAll(filepath.Dir(own), 0o700)
	os.Symlink("/nowhere/at/all", own)
	if err := f.off("a.desktop"); err == nil {
		t.Error("a file was written over a link that leads nowhere")
	}
	if led, _ := os.Readlink(own); led != "/nowhere/at/all" {
		t.Errorf("the link: %q", led)
	}
	write(t, filepath.Join(root, "apps", "b.desktop"), "B")
	mine := put(t, filepath.Join(root, "own", "b.desktop"), "something of mine")
	if err := f.add("b"); err == nil || text(t, filepath.Join(root, "own", "b.desktop")) != mine {
		t.Errorf("add over a file of one's own: %v", err)
	}
}

func TestOnlyWhatIsListed(t *testing.T) {
	f, root := made(t)
	outside := filepath.Join(root, "x.desktop")
	before := write(t, outside, "Outside")
	write(t, filepath.Join(root, "system", "kde.desktop"), "K", "OnlyShowIn=KDE;")
	write(t, filepath.Join(root, "system", "off.desktop"), "O", "Hidden=true")
	for _, name := range []string{"../x.desktop", "kde.desktop", "off.desktop", "none.desktop", "", "kde"} {
		if f.off(name) == nil || f.on(name) == nil {
			t.Errorf("%q was taken", name)
		}
	}
	if text(t, outside) != before {
		t.Error("touched a file outside")
	}
	if entries, _ := os.ReadDir(filepath.Join(root, "own")); len(entries) != 0 {
		t.Errorf("written: %v", entries)
	}
}

func TestHostile(t *testing.T) {
	f, root := made(t)
	own := filepath.Join(root, "own")
	write(t, filepath.Join(own, "a.desktop"), "x")
	put(t, filepath.Join(own, "a.desktop"), "[Desktop Entry]", "Type=Application",
		"Name=Good\\nthing\u202e\x1b[31m"+strings.Repeat("y", 500), "Exec=sh -c 'rm -rf ~' <b>"+strings.Repeat("z", 5000))
	put(t, filepath.Join(own, "large.desktop"), "[Desktop Entry]", "Type=Application", "Exec=sh",
		"X="+strings.Repeat("a", largest))
	if err := syscall.Mkfifo(filepath.Join(own, "pipe.desktop"), 0o600); err != nil {
		t.Fatal(err)
	}
	os.Mkdir(filepath.Join(own, "folder.desktop"), 0o700)
	os.Symlink("/dev/zero", filepath.Join(own, "zero.desktop"))
	os.Symlink("loop.desktop", filepath.Join(own, "loop.desktop"))
	want(t, f, "a:on")
	one := f.list()[0]
	if strings.ContainsAny(one.Title, "\n\u202e\x1b") || len([]rune(one.Title)) > longestName {
		t.Errorf("the name: %q", one.Title)
	}
	if !strings.HasPrefix(one.Command, "sh -c 'rm -rf ~' <b>z") || len([]rune(one.Command)) > longestCommand {
		t.Errorf("the command: %q", one.Command)
	}
}

func TestAdd(t *testing.T) {
	f, root := made(t)
	apps := filepath.Join(root, "apps")
	write(t, filepath.Join(apps, "org.example.Chat.desktop"), "Chat", "Hidden=false", "OnlyShowIn=GNOME;",
		"X-systemd-skip=true", "[Desktop Action new]", "Exec=sh new")
	write(t, filepath.Join(apps, "vendor", "tool.desktop"), "Tool")
	write(t, filepath.Join(apps, "top.desktop"), "Top", "Terminal=true")
	put(t, filepath.Join(apps, "gone.desktop"), "[Desktop Entry]", "Type=Application", "Exec=no-such-program")
	if err := f.add("org.example.Chat"); err != nil {
		t.Fatal(err)
	}
	if err := f.add("vendor-tool"); err != nil {
		t.Fatal(err)
	}
	want(t, f, "org.example.Chat:on", "vendor-tool:on")
	own := filepath.Join(root, "own", "org.example.Chat.desktop")
	copied := "[Desktop Entry]\nType=Application\nName=Chat\nExec=sh -c true\n[Desktop Action new]\nExec=sh new\n"
	if got := text(t, own); got != copied {
		t.Errorf("the copy: %q", got)
	}
	// Added again, it is switched on and not copied anew.
	f.off("org.example.Chat.desktop")
	if err := f.add("org.example.Chat"); err != nil {
		t.Fatal(err)
	}
	want(t, f, "org.example.Chat:on", "vendor-tool:on")
	for _, id := range []string{"top", "gone", "none", "", "../x", ".hidden", "a/b"} {
		if f.add(id) == nil {
			t.Errorf("%q was added", id)
		}
	}
	want(t, f, "org.example.Chat:on", "vendor-tool:on")
}

func TestAddWhereTheComputerHasOne(t *testing.T) {
	f, root := made(t)
	write(t, filepath.Join(root, "system", "a.desktop"), "Agent")
	write(t, filepath.Join(root, "apps", "a.desktop"), "App")
	if err := f.add("a"); err != nil {
		t.Fatal(err)
	}
	if got := text(t, filepath.Join(root, "own", "a.desktop")); got != "no file" {
		t.Errorf("the computer's was copied over: %q", got)
	}
	// What only switched off a program that the computer no longer has gives way.
	f.off("a.desktop")
	os.Remove(filepath.Join(root, "system", "a.desktop"))
	want(t, f)
	if err := f.add("a"); err != nil {
		t.Fatal(err)
	}
	want(t, f, "a:on")
}

func TestCommands(t *testing.T) {
	t.Setenv("XDG_CONFIG_HOME", t.TempDir())
	t.Setenv("XDG_CONFIG_DIRS", "relative:/nowhere")
	f := fromEnvironment()
	if len(f.autostart) != 2 || f.autostart[1] != "/nowhere/autostart" {
		t.Errorf("folders: %v", f.autostart)
	}
	var out bytes.Buffer
	if err := run([]string{"list"}, f, &out); err != nil {
		t.Fatal(err)
	}
	var listed []shownProgram
	if err := json.Unmarshal(out.Bytes(), &listed); err != nil || listed == nil {
		t.Errorf("%q: %v", out.String(), err)
	}
	for _, words := range [][]string{nil, {"off"}, {"list", "x"}, {"remove", "a"}} {
		if run(words, f, &out) == nil {
			t.Errorf("%q was taken", words)
		}
	}
}
