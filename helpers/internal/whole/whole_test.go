// SPDX-License-Identifier: GPL-3.0-or-later

package whole

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestWrite(t *testing.T) {
	folder := t.TempDir()
	target, path := filepath.Join(folder, "target"), filepath.Join(folder, "file")
	os.WriteFile(target, []byte("theirs"), 0o600)
	if err := os.Symlink(target, path); err != nil {
		t.Fatal(err)
	}
	if err := Write(path, []byte("new"), 0o640); err != nil {
		t.Fatal(err)
	}
	info, err := os.Lstat(path)
	if err != nil || info.Mode() != 0o640 {
		t.Errorf("%v %v", info.Mode(), err)
	}
	if data, _ := os.ReadFile(target); string(data) != "theirs" {
		t.Errorf("written through the link: %q", data)
	}
	if Write(filepath.Join(folder, "none", "file"), nil, 0o600) == nil {
		t.Error("no folder, no error")
	}
	// Nothing is left of a write that did not take place.
	os.Mkdir(filepath.Join(folder, "taken"), 0o700)
	os.WriteFile(filepath.Join(folder, "taken", "in"), nil, 0o600)
	if Write(filepath.Join(folder, "taken"), nil, 0o600) == nil {
		t.Error("a folder was replaced")
	}
	if entries, _ := os.ReadDir(folder); len(entries) != 3 {
		t.Errorf("left behind: %v", entries)
	}
}

func TestLink(t *testing.T) {
	folder := t.TempDir()
	path := filepath.Join(folder, "file")
	os.WriteFile(path, []byte("kept"), 0o600)
	// Longer than a link can be.
	if Link(strings.Repeat("a", 5000), path) == nil {
		t.Error("no error")
	}
	if data, _ := os.ReadFile(path); string(data) != "kept" {
		t.Errorf("the file is gone: %q", data)
	}
	if err := Link("/nowhere", path); err != nil {
		t.Fatal(err)
	}
	if led, _ := os.Readlink(path); led != "/nowhere" {
		t.Errorf("%q", led)
	}
	if entries, _ := os.ReadDir(folder); len(entries) != 1 {
		t.Errorf("left behind: %v", entries)
	}
}
