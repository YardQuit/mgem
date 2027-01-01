// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"os"
	"path/filepath"
	"testing"
)

// What another program writes while the line is put in is not lost.
func TestBashrcChangedMeanwhileIsReadAgain(t *testing.T) {
	home := t.TempDir()
	t.Setenv("HOME", home)
	rc := filepath.Join(home, ".bashrc")
	os.WriteFile(rc, []byte("a=1\n"), 0o600)
	defer func() { beforeRename = func() {} }()
	beforeRename = func() {
		beforeRename = func() {}
		os.WriteFile(rc, []byte("a=1\nb=2\n"), 0o600)
	}
	found, err := toolboxesIn(t, "on")
	if text, _ := os.ReadFile(rc); err != nil || !found.On || string(text) != "a=1\nb=2\n"+string(containerLine)+"\n" {
		t.Fatalf("%v %q", err, text)
	}
	// One that is written over and over is left alone.
	count := byte('0')
	os.WriteFile(rc, []byte(string(containerLine)+"\n"), 0o600)
	beforeRename = func() {
		count++
		os.WriteFile(rc, []byte(string(containerLine)+"\n#"+string(count)+"\n"), 0o600)
	}
	if _, err := toolboxesIn(t, "off"); err == nil {
		t.Error("no trouble told")
	}
	if left, _ := filepath.Glob(filepath.Join(home, ".*.part")); len(left) != 0 {
		t.Error("left behind:", left)
	}
}
