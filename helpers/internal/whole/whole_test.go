// SPDX-License-Identifier: GPL-3.0-or-later

package whole

import (
	"errors"
	"io"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"syscall"
	"testing"
)

func TestRead(t *testing.T) {
	folder := t.TempDir()
	at := func(name string) string { return filepath.Join(folder, name) }
	os.WriteFile(at("file"), []byte("1234"), 0o600)
	os.Symlink(at("file"), at("link"))
	syscall.Mkfifo(at("pipe"), 0o600)
	if data, err := Read(at("file"), 4); string(data) != "1234" || err != nil {
		t.Errorf("%q, %v", data, err)
	}
	for _, name := range []string{"link", "pipe", ".", "none"} {
		if data, err := Read(at(name), 4); err == nil {
			t.Errorf("%s: %q", name, data)
		}
	}
	if data, err := Read(at("file"), 3); err == nil || data != nil {
		t.Errorf("one that is too large: %q, %v", data, err)
	}
}

func TestReadOf(t *testing.T) {
	path := filepath.Join(t.TempDir(), "file")
	os.WriteFile(path, []byte("inside"), 0o644)
	if data, err := ReadOf(uint32(os.Getuid()), path, 6); err != nil || string(data) != "inside" {
		t.Errorf("%q, %v", data, err)
	}
	if data, err := ReadOf(uint32(os.Getuid())+1, path, 6); err == nil || data != nil {
		t.Errorf("%q of somebody else", data)
	}
}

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

func TestAdd(t *testing.T) {
	folder := t.TempDir()
	name := func(n int) string { return filepath.Join(folder, strings.Repeat("a", n)) }
	os.WriteFile(name(1), []byte("theirs"), 0o600)
	os.Symlink(filepath.Join(folder, "target"), name(2))
	path, err := Add(name, []byte("new"), 0o640)
	if err != nil || path != name(3) {
		t.Fatal(path, err)
	}
	if facts, _ := os.Lstat(path); facts.Mode() != 0o640 {
		t.Error(facts.Mode())
	}
	if data, _ := os.ReadFile(name(1)); string(data) != "theirs" {
		t.Errorf("written over: %q", data)
	}
	if entries, _ := os.ReadDir(folder); len(entries) != 3 {
		t.Errorf("left behind: %v", entries)
	}
	if _, err := Add(func(int) string { return name(1) }, nil, 0o600); err == nil {
		t.Error("no free name, no error")
	}
}

func TestAddLeavesNoOtherName(t *testing.T) {
	folder := t.TempDir()
	file, err := nameless(folder)
	if err != nil {
		t.Fatal("there are no files without a name here: ", err)
	}
	file.Close()
	// Whatever ends the program at any moment, only the names that were asked for are there.
	done := make(chan bool)
	go func() {
		for n := range 300 {
			name := func(int) string { return filepath.Join(folder, strconv.Itoa(n)) }
			if _, err := Add(name, []byte("new"), 0o600); err != nil {
				t.Error(err)
			}
		}
		close(done)
	}()
	for {
		select {
		case <-done:
			return
		default:
			if parts, _ := filepath.Glob(filepath.Join(folder, ".*")); len(parts) > 0 {
				t.Fatalf("%v was there for a moment", parts)
			}
		}
	}
}

func TestAFileWrittenBitByBit(t *testing.T) {
	folder, memory := t.TempDir(), t.TempDir()
	t.Setenv("XDG_RUNTIME_DIR", memory)
	for _, elsewhere := range []bool{false, true} {
		name := func(n int) string { return filepath.Join(folder, strconv.FormatBool(elsewhere)+strconv.Itoa(n)) }
		file, err := New(folder)
		if err != nil {
			t.Fatal(err)
		}
		if elsewhere {
			// As on a file system that has no files without a name.
			file.Close()
			held, err := nameless(memory)
			if err != nil {
				t.Fatal(err)
			}
			file = &File{file: held, elsewhere: true}
		}
		for _, bit := range []string{"one ", "two"} {
			if _, err := file.Write([]byte(bit)); err != nil {
				t.Error(err)
			}
		}
		if left, _ := os.ReadDir(memory); len(left) != 0 {
			t.Error("it has a name:", left)
		}
		if err := os.WriteFile(name(1), []byte("old"), 0o600); err != nil {
			t.Fatal(err)
		}
		path, err := file.Name(name, 0o600)
		file.Close()
		if err != nil || path != name(2) {
			t.Error(path, err)
		}
		if data, _ := os.ReadFile(path); string(data) != "one two" {
			t.Errorf("%q", data)
		}
		if data, _ := os.ReadFile(name(1)); string(data) != "old" {
			t.Error("written over")
		}
		// One that is closed without a name is gone.
		file, _ = New(folder)
		file.Write([]byte("nothing"))
		file.Close()
	}
	if left, _ := os.ReadDir(folder); len(left) != 4 {
		t.Error("left behind:", left)
	}
}

func TestDrop(t *testing.T) {
	folder := t.TempDir()
	name := func(n int) string { return filepath.Join(folder, strconv.Itoa(n)) }
	begin := func(elsewhere bool) *File {
		held, err := nameless(folder)
		if err != nil {
			t.Fatal(err)
		}
		t.Cleanup(func() { held.Close() })
		return &File{file: held, elsewhere: elsewhere}
	}
	for _, elsewhere := range []bool{false, true} {
		early := begin(elsewhere)
		if !early.Drop() {
			t.Error("it has no name yet")
		}
		if path, err := early.Name(name, 0o600); !errors.Is(err, ErrDropped) || path != "" {
			t.Error(path, err)
		}
		late := begin(elsewhere)
		if _, err := late.Write([]byte("new")); err != nil {
			t.Fatal(err)
		}
		if err := os.WriteFile(name(1), []byte("theirs"), 0o600); err != nil {
			t.Fatal(err)
		}
		path, err := late.Name(name, 0o640)
		if err != nil || path != name(2) || late.Drop() {
			t.Error("dropped with a name:", path, err)
		}
		if data, _ := os.ReadFile(path); string(data) != "new" {
			t.Errorf("it has %q", data)
		}
		if facts, err := os.Stat(path); err != nil || facts.Mode() != 0o640 {
			t.Error(facts, err)
		}
		if data, _ := os.ReadFile(name(1)); string(data) != "theirs" {
			t.Errorf("written over: %q", data)
		}
		if left, _ := os.ReadDir(folder); len(left) != 2 {
			t.Error("left behind:", left)
		}
		os.Remove(name(1))
		if err := os.Remove(path); err != nil {
			t.Error(err)
		}
	}
	// In the middle of the copying, which is what takes long on a memory stick.
	const size = 4 << 30
	large := begin(true)
	if err := large.file.Truncate(size); err != nil {
		t.Fatal(err)
	}
	done := make(chan error)
	go func() {
		_, err := large.Name(name, 0o600)
		done <- err
	}()
	for {
		if there, _ := os.ReadDir(folder); len(there) > 0 {
			if first := there[0].Name(); !strings.HasPrefix(first, ".1-") || !strings.HasSuffix(first, ".part") {
				t.Error("half a file under its real name:", first)
			}
			break
		}
	}
	if !large.Drop() {
		t.Fatal("it was copied too fast for this test")
	}
	if left, _ := os.ReadDir(folder); len(left) != 0 {
		t.Error("left behind at once:", left)
	}
	if err := <-done; !errors.Is(err, ErrDropped) {
		t.Error(err)
	}
	if at, err := large.file.Seek(0, io.SeekCurrent); err != nil || at == size {
		t.Error("copied to the end for nothing:", at, err)
	}
	if left, _ := os.ReadDir(folder); len(left) != 0 {
		t.Error("left behind:", left)
	}
}
