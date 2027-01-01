// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"bytes"
	"context"
	"encoding/json"
	"maps"
	"os"
	"os/exec"
	"path/filepath"
	"slices"
	"strings"
	"sync"
	"syscall"
	"testing"
	"time"

	"mgem/helpers/internal/desktop"
)

// made sets up a person's folder, the computer's and the installed programs.
func made(t *testing.T) (folders, string) {
	t.Helper()
	root := t.TempDir()
	t.Setenv("PATH", "/usr/bin:/bin")
	// No test reaches the bus of a session: one that wants a store of permissions makes its own.
	t.Setenv("DBUS_SESSION_BUS_ADDRESS", "unix:path="+filepath.Join(root, "no-bus"))
	f := folders{
		autostart:    []string{filepath.Join(root, "own"), filepath.Join(root, "system")},
		applications: []string{filepath.Join(root, "apps-own"), filepath.Join(root, "apps")},
		desktops:     "MGEM:Hyprland",
		environment:  []string{"PATH=/usr/bin:/bin", "HOME=" + root},
		generator:    generator,
		limit:        10 * time.Second,
		stop:         context.Background(),
	}
	if _, err := os.Stat(generator); err != nil {
		// A package can be built without systemd. MGEM's own containers for tests set this, and have it.
		if os.Getenv("THROWAWAY_CONTAINER") != "" {
			t.Fatal("these tests need systemd's generator: ", err)
		}
		t.Skip("there is no systemd")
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

func list(t *testing.T, f folders) []shownProgram {
	t.Helper()
	listed, err := f.list()
	if err != nil {
		t.Fatal(err)
	}
	return listed
}

// state is what is listed, as "name:on" and "name:off", with ":lost" for one that does not start.
func state(t *testing.T, f folders) []string {
	t.Helper()
	var found []string
	for _, one := range list(t, f) {
		on := ":off"
		if one.On {
			on = ":on"
		}
		if one.Lost != "" {
			on += ":lost"
		}
		found = append(found, strings.TrimSuffix(one.Name, ".desktop")+on)
	}
	slices.Sort(found)
	return found
}

func want(t *testing.T, f folders, listed ...string) {
	t.Helper()
	if got := state(t, f); !slices.Equal(got, listed) {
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
	want(t, f, "for-hyprland:on", "no-program:on:lost", "not-kde:on", "plain:on", "quoted:on", "try:on")

	// The person's file decides, also over a name without .desktop.
	write(t, filepath.Join(root, "own", "plain.desktop"), "Own", "Hidden=true")
	write(t, filepath.Join(root, "own", "kde.desktop"), "Now here")
	write(t, filepath.Join(root, "own", "try"), "No suffix", "OnlyShowIn=KDE;")
	want(t, f, "for-hyprland:on", "kde:on", "no-program:on:lost", "not-kde:on", "plain:off", "quoted:on")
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
	if listed := list(t, f); listed[0].Title != "Agent" || listed[0].Command != "sh -c true" || listed[0].Icon != "x" {
		t.Errorf("told of by the computer's file: %+v", listed[0])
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

func TestOwnLink(t *testing.T) {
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
		"X="+strings.Repeat("a", desktop.Largest))
	if err := syscall.Mkfifo(filepath.Join(own, "pipe.desktop"), 0o600); err != nil {
		t.Fatal(err)
	}
	os.Mkdir(filepath.Join(own, "folder.desktop"), 0o700)
	os.Symlink("/dev/zero", filepath.Join(own, "zero.desktop"))
	os.Symlink("loop.desktop", filepath.Join(own, "loop.desktop"))
	// systemd starts the large one, so it is listed.
	want(t, f, "a:on", "large:on")
	one := list(t, f)[0]
	if strings.ContainsAny(one.Title, "\n\u202e\x1b") || len([]rune(one.Title)) > longestName {
		t.Errorf("the name: %q", one.Title)
	}
	if !strings.HasPrefix(one.Command, "sh -c 'rm -rf ~' '<b>z") || len([]rune(one.Command)) > longestCommand {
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
	// What systemd started with decides where it looks, which a container has not.
	f, _ := made(t)
	f.autostart = listFolders([]string{"HOME=/h", "XDG_CONFIG_DIRS=relative:/nowhere"},
		"XDG_CONFIG_HOME", ".config", "XDG_CONFIG_DIRS", "/etc/xdg", "autostart")
	if !slices.Equal(f.autostart, []string{"/h/.config/autostart", "/nowhere/autostart"}) {
		t.Errorf("folders: %v", f.autostart)
	}
	var out bytes.Buffer
	if err := run([]string{"list"}, f, &out); err != nil {
		t.Fatal(err)
	}
	var listed listing
	if err := json.Unmarshal(out.Bytes(), &listed); err != nil || listed.Programs == nil ||
		!slices.Equal(listed.Folders, f.autostart) {
		t.Errorf("%q: %v", out.String(), err)
	}
	for _, words := range [][]string{nil, {"off"}, {"list", "x"}, {"remove", "a"}} {
		if run(words, f, &out) == nil {
			t.Errorf("%q was taken", words)
		}
	}
}

// What systemd reads and a simpler reader would not.
func TestAsSystemdReads(t *testing.T) {
	f, root := made(t)
	entry := func(name string, lines ...string) {
		put(t, filepath.Join(root, "system", name+".desktop"), lines...)
	}
	entry("single", "[Desktop Entry]", "Type=Application", "Exec='sh' -c true")
	entry("inside", "[Desktop Entry]", "Type=Application", `Exec=s"h" -c true`)
	entry("marked", "\ufeff[Desktop Entry]", "Type=Application", "Exec=sh")
	entry("empty-try", "[Desktop Entry]", "Type=Application", "Exec=sh", "TryExec=")
	want(t, f, "inside:on", "marked:on", "single:on")
	for _, name := range []string{"inside", "marked", "single"} {
		if err := f.off(name + ".desktop"); err != nil {
			t.Fatal(err)
		}
	}
	want(t, f, "inside:off", "marked:off", "single:off")
	if err := f.on("marked.desktop"); err != nil {
		t.Fatal(err)
	}
	want(t, f, "inside:off", "marked:on", "single:off")
}

func TestOnlyWhatSystemdTakes(t *testing.T) {
	f, root := made(t)
	own := filepath.Join(root, "own")
	for _, name := range []string{"a.desktop~", "b.desktop.bak", "c.desktop.rpmsave", ".d.desktop", ".e.desktop-1.part",
		"f.desktop"} {
		write(t, filepath.Join(own, name), name)
	}
	listed := state(t, f)
	for _, name := range listed {
		if strings.ContainsAny(name, "~") || strings.HasPrefix(name, ".") || strings.Contains(name, ".rpmsave") {
			t.Errorf("a backup is listed: %q", listed)
		}
	}
}

func TestProgramNotFound(t *testing.T) {
	f, root := made(t)
	login := filepath.Join(root, "bin")
	program := filepath.Join(login, "mine")
	put(t, program, "#!/bin/sh")
	os.Chmod(program, 0o755)
	t.Setenv("PATH", login+":/usr/bin")
	put(t, filepath.Join(root, "apps", "mine.desktop"), "[Desktop Entry]", "Type=Application", "Name=Mine",
		"TryExec=mine", "Exec=mine --hidden")
	put(t, filepath.Join(root, "system", "bare.desktop"), "[Desktop Entry]", "Type=Application", "Exec=mine")
	put(t, filepath.Join(root, "system", "bare-kde.desktop"), "[Desktop Entry]", "Type=Application", "Exec=mine",
		"OnlyShowIn=KDE;")
	// Only the login finds it, not systemd.
	want(t, f, "bare:on:lost")
	if err := f.add("mine"); err != nil {
		t.Fatal(err)
	}
	want(t, f, "bare:on:lost", "mine:on")
	got := text(t, filepath.Join(root, "own", "mine.desktop"))
	if !strings.Contains(got, "\nTryExec="+program+"\n") || !strings.Contains(got, "\nExec="+program+" --hidden\n") {
		t.Errorf("%q", got)
	}
	if err := f.off("bare.desktop"); err != nil {
		t.Fatal(err)
	}
	want(t, f, "bare:off:lost", "mine:on")
}

func TestLinkedApplications(t *testing.T) {
	f, root := made(t)
	write(t, filepath.Join(root, "dotfiles", "apps", "a.desktop"), "A")
	write(t, filepath.Join(root, "dotfiles", "vendor", "b.desktop"), "B")
	if err := os.Symlink(filepath.Join(root, "dotfiles", "apps"), filepath.Join(root, "apps-own")); err != nil {
		t.Fatal(err)
	}
	os.Mkdir(filepath.Join(root, "apps"), 0o700)
	os.Symlink(filepath.Join(root, "dotfiles", "vendor"), filepath.Join(root, "apps", "vendor"))
	// In a circle.
	os.Symlink(".", filepath.Join(root, "apps", "again"))
	for _, id := range []string{"a", "vendor-b"} {
		if err := f.add(id); err != nil {
			t.Error(err)
		}
	}
	want(t, f, "a:on", "vendor-b:on")
	if f.add("none") == nil {
		t.Error("none was added")
	}
}

func TestLinkComesBack(t *testing.T) {
	for name, more := range map[string]string{"with a Hidden line": "Hidden=false", "that is off itself": "Hidden=true"} {
		t.Run(name, func(t *testing.T) {
			f, root := made(t)
			target := filepath.Join(root, "apps", "a.desktop")
			before := write(t, target, "Linked", more)
			own := filepath.Join(root, "own", "a.desktop")
			os.MkdirAll(filepath.Dir(own), 0o700)
			os.Symlink(target, own)
			if more == "Hidden=false" {
				if err := f.off("a.desktop"); err != nil {
					t.Fatal(err)
				}
			}
			if err := f.on("a.desktop"); err != nil {
				t.Fatal(err)
			}
			want(t, f, "a:on")
			led, _ := os.Readlink(own)
			if back := more == "Hidden=false"; back != (led == target) {
				t.Errorf("the link: %q", led)
			}
			if text(t, target) != before {
				t.Error("written through the link")
			}
		})
	}
}

// Two windows switching at once.
func TestOffAtOnce(t *testing.T) {
	for range 20 {
		f, root := made(t)
		target := filepath.Join(root, "apps", "a.desktop")
		write(t, target, "Linked")
		own := filepath.Join(root, "own", "a.desktop")
		os.MkdirAll(filepath.Dir(own), 0o700)
		os.Symlink(target, own)
		var both sync.WaitGroup
		for range 2 {
			both.Go(func() {
				if err := f.off("a.desktop"); err != nil {
					t.Error(err)
				}
			})
		}
		both.Wait()
		if err := f.on("a.desktop"); err != nil {
			t.Fatal(err)
		}
		if led, _ := os.Readlink(own); led != target || t.Failed() {
			t.Fatalf("the link: %q", led)
		}
	}
}

func TestUnreadableOfOnesOwn(t *testing.T) {
	f, root := made(t)
	write(t, filepath.Join(root, "system", "a.desktop"), "Agent")
	path := filepath.Join(root, "own", "a.desktop")
	write(t, path, "Own")
	if err := os.Chmod(path, 0); err != nil {
		t.Fatal(err)
	}
	// It holds its name, so that the computer's is not shown as what starts.
	want(t, f)
}

func TestNameThatIsNotText(t *testing.T) {
	f, root := made(t)
	write(t, filepath.Join(root, "system", "a\xff%2F.desktop"), "Odd")
	listed := list(t, f)
	if len(listed) != 1 {
		t.Fatal(listed)
	}
	data, _ := json.Marshal(listed)
	var back []shownProgram
	json.Unmarshal(data, &back)
	if err := f.off(back[0].Name); err != nil {
		t.Fatal(err)
	}
	if listed = list(t, f); listed[0].On {
		t.Error("still on")
	}
	if err := f.on(back[0].Name); err != nil {
		t.Fatal(err)
	}
}

// What systemd starts is in the list, also what cannot be read or told apart here.
func TestWhatStartsIsListed(t *testing.T) {
	f, root := made(t)
	system, own := filepath.Join(root, "system"), filepath.Join(root, "own")
	write(t, filepath.Join(system, "two\nlines-x.desktop"), "Lines")
	write(t, filepath.Join(system, "large.desktop"), "Large", "X="+strings.Repeat("a", desktop.Largest))
	write(t, filepath.Join(own, "mine.desktop"), "Mine", "X="+strings.Repeat("a", desktop.Largest))
	want(t, f, "large:on", "mine:on", "two\nlines-x:on")
	for _, one := range list(t, f) {
		if one.Name == "large.desktop" && (one.Title != "large" || one.Command != "") {
			t.Errorf("%+v", one)
		}
	}
	// The computer's can be switched off by a file of one's own; that one cannot be changed.
	for _, name := range []string{"two\nlines-x.desktop", "large.desktop"} {
		if err := f.off(name); err != nil {
			t.Fatal(err)
		}
	}
	if f.off("mine.desktop") == nil {
		t.Error("a file that cannot be read was taken")
	}
	want(t, f, "large:off", "mine:on", "two\nlines-x:off")
	for _, name := range []string{"two\nlines-x.desktop", "large.desktop"} {
		if err := f.on(name); err != nil {
			t.Fatal(err)
		}
	}
	want(t, f, "large:on", "mine:on", "two\nlines-x:on")
}

// standIn puts a command of this name before all others.
func standIn(t *testing.T, folder, name, script string) {
	t.Helper()
	path := filepath.Join(folder, name)
	put(t, path, "#!/bin/sh", script)
	if err := os.Chmod(path, 0o755); err != nil {
		t.Fatal(err)
	}
}

// Where the environment of systemd's process cannot be read, systemd is asked.
func TestAskedWhereItCannotBeRead(t *testing.T) {
	folder := t.TempDir()
	t.Setenv("PATH", folder+":/usr/bin:/bin")
	t.Setenv("XDG_RUNTIME_DIR", folder)
	standIn(t, folder, "systemctl", "exit 1")
	standIn(t, folder, "busctl", `echo '{"type":"as","data":["HOME=/h","PATH=/added:/usr/bin","X=1"]}'`)
	// Without a session nothing has been added. During one the note of what was before is needed to tell.
	session := func(state string) {
		standIn(t, folder, "systemctl", `case "$*" in *is-active*) echo `+state+` ;; *) exit 1 ;; esac`)
	}
	session("inactive")
	if env, err := systemdEnvironment(context.Background()); err != nil || variable(env, "PATH") != "/added:/usr/bin" {
		t.Errorf("%q %v", env, err)
	}
	session("active")
	if env, err := systemdEnvironment(context.Background()); err == nil {
		t.Errorf("guessed: %q", env)
	}
	put(t, filepath.Join(folder, "mgem-folders.before"), "PATH", "/usr/bin", "/added:/usr/bin",
		"XDG_DATA_DIRS", "", "/x")
	env, err := systemdEnvironment(context.Background())
	if err != nil || variable(env, "PATH") != "/usr/bin" || variable(env, "XDG_DATA_DIRS") != "" ||
		variable(env, "X") != "1" {
		t.Errorf("what the session added is there: %q %v", env, err)
	}
	// The login's own is never taken for systemd's.
	standIn(t, folder, "busctl", "exit 1")
	if env, err := systemdEnvironment(context.Background()); err == nil {
		t.Errorf("guessed: %q", env)
	}
}

// TestMain also serves as the helper itself, with a generator that does not end.
func TestMain(m *testing.M) {
	if os.Getenv("AUTOSTART_HELPER") != "" {
		generator = os.Getenv("MGEM_AUTOSTART_GENERATOR")
		main()
		os.Exit(0)
	}
	os.Exit(m.Run())
}

// endless returns a generator that writes down its number and stays.
func endless(t *testing.T, root string) (string, string) {
	t.Helper()
	number := filepath.Join(root, "number")
	standIn(t, root, "endless", "echo $$ > "+number+".new && mv "+number+".new "+number+"; exec sleep 60")
	return filepath.Join(root, "endless"), number
}

// gone reports whether the process whose number is in the file has ended within some seconds.
func gone(number string) bool {
	data, _ := os.ReadFile(number)
	process := "/proc/" + strings.TrimSpace(string(data))
	for range 300 {
		status, err := os.ReadFile(process + "/stat")
		if err != nil || strings.Contains(string(status), ") Z ") {
			return true
		}
		time.Sleep(10 * time.Millisecond)
	}
	return false
}

func folderCount(t *testing.T, folder string) int {
	t.Helper()
	found, err := filepath.Glob(filepath.Join(folder, "mgem-autostart-*"))
	if err != nil {
		t.Fatal(err)
	}
	return len(found)
}

func TestGeneratorThatDoesNotEnd(t *testing.T) {
	f, root := made(t)
	t.Setenv("XDG_RUNTIME_DIR", root)
	var number string
	f.generator, number = endless(t, root)
	f.limit = 500 * time.Millisecond
	since := time.Now()
	_, err := f.list()
	if err == nil || !strings.Contains(err.Error(), "within") || time.Since(since) > 10*time.Second {
		t.Errorf("%v after %v", err, time.Since(since))
	}
	if !gone(number) || folderCount(t, root) != 0 {
		t.Error("the generator or its folder is left")
	}
}

// As the page does when it reads anew.
func TestCutOff(t *testing.T) {
	root := t.TempDir()
	// Stand-ins for systemd, so that the helper gets as far as the generator, which is put in its place.
	_, number := endless(t, root)
	standIn(t, root, "systemctl", "exit 1")
	standIn(t, root, "busctl", `echo '{"type":"as","data":["HOME=`+root+`"]}'`)
	put(t, filepath.Join(root, "mgem-folders.before"), "PATH", "", "")
	helper := exec.Command(os.Args[0], "list")
	helper.Env = []string{"AUTOSTART_HELPER=1", "PATH=" + root + ":/usr/bin:/bin", "XDG_RUNTIME_DIR=" + root,
		"MGEM_AUTOSTART_GENERATOR=" + filepath.Join(root, "endless")}
	if err := helper.Start(); err != nil {
		t.Fatal(err)
	}
	for range 500 {
		if _, err := os.Stat(number); err == nil {
			break
		}
		time.Sleep(10 * time.Millisecond)
	}
	if folderCount(t, root) != 1 {
		t.Fatal("the generator did not start")
	}
	helper.Process.Signal(syscall.SIGTERM)
	helper.Wait()
	if !gone(number) || folderCount(t, root) != 0 {
		t.Error("the generator or its folder is left")
	}
}

// What systemd will not load is said not to start.
func TestUnitsThatSystemdRefuses(t *testing.T) {
	f, root := made(t)
	for _, name := range []string{"good", "masked-one", "broken"} {
		write(t, filepath.Join(root, "system", name+".desktop"), name)
	}
	t.Setenv("PATH", root+":/usr/bin:/bin")
	standIn(t, root, "systemctl", `for unit; do case "$unit" in
	app-good@*) state=loaded ;;
	app-masked*) state=masked ;;
	app-broken@*) state=bad-setting ;;
	*) continue ;;
esac
printf 'Id=%s\nLoadState=%s\n\n' "$unit" "$state"; done`)
	why := map[string]string{}
	for _, one := range list(t, f) {
		why[one.Name] = one.Lost
	}
	want := map[string]string{"good.desktop": "", "masked-one.desktop": "masked", "broken.desktop": "refused"}
	if !maps.Equal(why, want) {
		t.Errorf("%v, not %v", why, want)
	}
}
