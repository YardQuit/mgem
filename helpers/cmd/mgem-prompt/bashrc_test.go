// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"bytes"
	"encoding/json"
	"os"
	"path/filepath"
	"syscall"
	"testing"
)

// The line in ~/.bashrc is put there once and taken away again, and nothing else changes.
func TestTheLineForContainers(t *testing.T) {
	for _, before := range []string{"", "a=1\n", "a=1\n\n", "\n", "# " + containerLine + "\n"} {
		with := withLine(before)
		if !hasLine(with) || withLine(with) != with {
			t.Errorf("%q: not there once: %q", before, with)
		}
		if after := withoutLine(with); after != before {
			t.Errorf("%q comes back as %q", before, after)
		}
	}
	// A last line without its end gets one, so that the line is one of its own.
	if got := withLine("a=1"); got != "a=1\n"+containerLine+"\n" {
		t.Errorf("%q", got)
	}
	// Put in the middle by hand, or followed by more.
	if got := withoutLine("a\n" + containerLine + "\nb\n"); got != "a\nb\n" {
		t.Errorf("%q", got)
	}
}

func toolboxesIn(t *testing.T, arguments ...string) (found struct {
	On         bool
	File, Line string
}, err error) {
	var out bytes.Buffer
	if err = toolboxes(arguments, &out); err == nil {
		err = json.Unmarshal(out.Bytes(), &found)
	}
	return found, err
}

func TestBashrcIsWrittenWhereItIs(t *testing.T) {
	home := t.TempDir()
	t.Setenv("HOME", home)
	rc, real := filepath.Join(home, ".bashrc"), filepath.Join(home, "dotfiles", "bashrc")
	os.Mkdir(filepath.Dir(real), 0o700)
	os.WriteFile(real, []byte("a=1"), 0o600)
	os.Chmod(real, 0o640)
	os.Symlink("dotfiles/bashrc", rc)

	if found, err := toolboxesIn(t); err != nil || found.On || found.File != "~/dotfiles/bashrc" {
		t.Fatal(found, err)
	}
	if found, err := toolboxesIn(t, "on"); err != nil || !found.On || found.Line != containerLine {
		t.Fatal(found, err)
	}
	link, err := os.Readlink(rc)
	info, _ := os.Stat(real)
	text, _ := os.ReadFile(real)
	if err != nil || link != "dotfiles/bashrc" || info.Mode().Perm() != 0o640 || string(text) != "a=1\n"+containerLine+"\n" {
		t.Fatalf("%q %v %v %q", link, err, info.Mode(), text)
	}
	// Once there, it is not written again.
	before := info.Sys().(*syscall.Stat_t).Ino
	toolboxesIn(t, "on")
	info, _ = os.Stat(real)
	if info.Sys().(*syscall.Stat_t).Ino != before {
		t.Error("written again")
	}
	if found, err := toolboxesIn(t, "off"); err != nil || found.On {
		t.Fatal(found, err)
	}
	if text, _ := os.ReadFile(real); string(text) != "a=1\n" {
		t.Errorf("%q", text)
	}
	if left, _ := filepath.Glob(filepath.Join(home, "dotfiles", ".bashrc-mgem-*")); len(left) != 0 {
		t.Error("left behind:", left)
	}
}

func TestBashrcThatCannotBeWritten(t *testing.T) {
	home := t.TempDir()
	t.Setenv("HOME", home)
	rc := filepath.Join(home, ".bashrc")
	// None yet: it is made.
	if found, err := toolboxesIn(t, "on"); err != nil || !found.On || found.File != "~/.bashrc" {
		t.Fatal(found, err)
	}
	os.Remove(rc)
	os.Symlink("nowhere/bashrc", rc)
	if _, err := toolboxesIn(t, "on"); err == nil {
		t.Error("a link that leads nowhere was replaced")
	}
	os.Remove(rc)
	syscall.Mkfifo(rc, 0o600)
	if _, err := toolboxesIn(t, "on"); err == nil {
		t.Error("a pipe was replaced")
	}
	if _, err := toolboxesIn(t, "maybe"); err == nil {
		t.Error("an unknown word was taken")
	}
}

func TestBashrcInAClosedFolder(t *testing.T) {
	if os.Getuid() == 0 {
		t.Skip("root can write anywhere")
	}
	home := t.TempDir()
	t.Setenv("HOME", home)
	rc := filepath.Join(home, ".bashrc")
	real := filepath.Join(home, "closed", "bashrc")
	os.Mkdir(filepath.Dir(real), 0o700)
	os.WriteFile(real, []byte("a=1\n"), 0o600)
	os.Symlink("closed/bashrc", rc)
	os.Chmod(filepath.Dir(real), 0o500)
	defer os.Chmod(filepath.Dir(real), 0o700)
	_, err := toolboxesIn(t, "on")
	if text, _ := os.ReadFile(real); err == nil || string(text) != "a=1\n" {
		t.Error(err, string(text))
	}
}

func TestContainerNames(t *testing.T) {
	runFolder = t.TempDir()
	defer func() { runFolder = "/run" }()
	t.Setenv("CONTAINER_ID", "")
	t.Setenv("DISTROBOX_ENTER_PATH", "")
	if name, kind := containerHere(); name != "" || kind != "" {
		t.Error(name, kind)
	}
	os.WriteFile(filepath.Join(runFolder, ".containerenv"), []byte("engine=\"x\"\nname=\"tools\"\n"), 0o600)
	if name, kind := containerHere(); name != "tools" || kind != "container" {
		t.Error(name, kind)
	}
	t.Setenv("CONTAINER_ID", "tools")
	if _, kind := containerHere(); kind != "distrobox" {
		t.Error(kind)
	}
	os.WriteFile(filepath.Join(runFolder, ".toolboxenv"), nil, 0o600)
	if _, kind := containerHere(); kind != "toolbox" {
		t.Error(kind)
	}
}

// Nothing is put after a last line that goes on: it would take the line as its own, or be broken by it.
func TestBashrcThatGoesOnIsLeftAlone(t *testing.T) {
	home := t.TempDir()
	t.Setenv("HOME", home)
	rc := filepath.Join(home, ".bashrc")
	for _, text := range []string{"a=1 \\\n", "a=1 \\", "a='open\n", "cat <<END\nx\n", "if true; then\n"} {
		os.WriteFile(rc, []byte(text), 0o600)
		_, err := toolboxesIn(t, "on")
		if found, _ := os.ReadFile(rc); err == nil || string(found) != text {
			t.Errorf("%q: %v, now %q", text, err, found)
		}
	}
	for _, text := range []string{"a=1 \\\\\n", "cat <<END\nx\nEND\n", "shopt -s extglob\nls !(a)\n"} {
		os.WriteFile(rc, []byte(text), 0o600)
		if found, err := toolboxesIn(t, "on"); err != nil || !found.On {
			t.Errorf("%q: %v", text, err)
		}
	}
}

// Off says that it is on while the file still loads the prompt.
func TestOffTellsWhatTheFileSays(t *testing.T) {
	home := t.TempDir()
	t.Setenv("HOME", home)
	text := containerLine + "echo more\n"
	os.WriteFile(filepath.Join(home, ".bashrc"), []byte(text), 0o600)
	if found, err := toolboxesIn(t, "off"); err != nil || !found.On {
		t.Fatal(found, err)
	}
}
