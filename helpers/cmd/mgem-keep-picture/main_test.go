// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"bytes"
	"errors"
	"fmt"
	"image"
	"image/png"
	"os"
	"path/filepath"
	"strings"
	"syscall"
	"testing"
	"time"

	"mgem/helpers/internal/dbus"
)

// ppm returns a picture in which the colour of each point tells its place.
func ppm(width, height int) []byte {
	out := fmt.Appendf(nil, "P6\n%d %d\n255\n", width, height)
	for y := range height {
		for x := range width {
			out = append(out, byte(x), byte(y), 7)
		}
	}
	return out
}

// withClipboard puts a wl-copy in the way that runs a script, and returns a folder for it.
func withClipboard(t *testing.T, script string) string {
	folder := t.TempDir()
	os.WriteFile(filepath.Join(folder, "wl-copy"), []byte("#!/bin/sh\ncd '"+folder+"'\n"+script), 0o700)
	t.Setenv("PATH", folder+":/usr/bin:/bin")
	return folder
}

func TestAPartKeepsItsVeryPixels(t *testing.T) {
	clipboard := withClipboard(t, `echo "$@" > asked; cat > pasted`)
	folder := filepath.Join(t.TempDir(), "Pictures", "Screenshots")
	kept := keep("new", bytes.NewReader(ppm(200, 100)), "33,5,121,95", folder)
	if kept.unsaved != nil || kept.uncopied != nil {
		t.Fatal(kept)
	}
	data, _ := os.ReadFile(kept.path)
	pasted, _ := os.ReadFile(filepath.Join(clipboard, "pasted"))
	if asked, _ := os.ReadFile(filepath.Join(clipboard, "asked")); string(asked) != "--type image/png\n" || !bytes.Equal(data, pasted) {
		t.Errorf("copied with %q, %d bytes for %d", asked, len(pasted), len(data))
	}
	picture, err := png.Decode(bytes.NewReader(data))
	if err != nil || picture.Bounds() != image.Rect(0, 0, 121, 95) {
		t.Fatal(err, picture.Bounds())
	}
	for y := range 95 {
		for x := range 121 {
			if r, g, b, a := picture.At(x, y).RGBA(); r>>8 != uint32(x+33) || g>>8 != uint32(y+5) || b>>8 != 7 || a>>8 != 255 {
				t.Fatalf("%d,%d is %d %d %d %d", x, y, r>>8, g>>8, b>>8, a>>8)
			}
		}
	}
	for _, place := range []string{kept.path, folder, filepath.Dir(folder)} {
		if facts, _ := os.Stat(place); facts.Mode().Perm()&0o077 != 0 {
			t.Errorf("%s: others can look into it: %v", place, facts.Mode())
		}
	}
	// Nothing but the picture is in the file: when, where and with what it was made is not.
	var kinds []string
	for at := 8; at < len(data); {
		length := int(data[at])<<24 | int(data[at+1])<<16 | int(data[at+2])<<8 | int(data[at+3])
		if kind := string(data[at+4 : at+8]); len(kinds) == 0 || kinds[len(kinds)-1] != kind {
			kinds = append(kinds, kind)
		}
		at += length + 12
	}
	if strings.Join(kinds, " ") != "IHDR IDAT IEND" {
		t.Errorf("the file has %v", kinds)
	}
}

func TestWhatIsNoPicture(t *testing.T) {
	good := string(ppm(20, 10))
	for name, one := range map[string]struct{ data, part string }{
		"empty":              {"", "0,0,1,1"},
		"another kind":       {"P5" + good[2:], "0,0,1,1"},
		"16 bits":            {strings.Replace(good, "255", "65535", 1), "0,0,1,1"},
		"too short":          {good[:len(good)-1], "0,0,20,10"},
		"no size":            {"P6\n0 10\n255\n", "0,0,1,1"},
		"less than none":     {"P6\n-20 -10\n255\n", "0,0,1,1"},
		"a size without it":  {"P6\n30000 8000\n255\nabc", "0,0,30000,8000"},
		"too large":          {"P6\n32768 32768\n255\n", "0,0,1,1"},
		"beyond the numbers": {"P6\n99999999999999999999 1\n255\n", "0,0,1,1"},
		"a part outside":     {good, "10,0,11,10"},
		"a part of nothing":  {good, "1,1,0,5"},
		"a part before it":   {good, "-1,0,5,5"},
		"more in the part":   {good, "0,0,5,5,5"},
		"words in the part":  {good, "0,0,5,5 x"},
		"no part":            {good, ""},
	} {
		if picture, err := cut(strings.NewReader(one.data), one.part); err == nil {
			t.Errorf("%s: a picture of %d bytes", name, len(picture))
		}
	}
}

func TestNamesNeverOverwrite(t *testing.T) {
	folder, now := t.TempDir(), time.Date(2026, 12, 31, 5, 4, 3, 0, time.UTC)
	first := filepath.Join(folder, "screenshot_2026-12-31_05-04-03.png")
	os.Symlink(filepath.Join(folder, "elsewhere"), first)
	for n, want := range []string{"_2.png", "_3.png"} {
		path, err := saveNew(folder, []byte{byte(n)}, now)
		if err != nil || path != strings.TrimSuffix(first, ".png")+want {
			t.Error(path, err)
		}
	}
	if _, err := os.Lstat(filepath.Join(folder, "elsewhere")); err == nil {
		t.Error("written through a link")
	}
	// Many at the same moment.
	paths := make(chan string)
	for n := range 20 {
		go func() {
			path, err := saveNew(folder, []byte{byte(n)}, now.Add(time.Hour))
			if data, _ := os.ReadFile(path); err != nil || len(data) != 1 || data[0] != byte(n) {
				path = fmt.Sprint("wrong: ", path, err)
			}
			paths <- path
		}()
	}
	seen := map[string]bool{}
	for range 20 {
		path := <-paths
		if seen[path] || strings.HasPrefix(path, "wrong") {
			t.Error("again", path)
		}
		seen[path] = true
	}
	if parts, _ := filepath.Glob(filepath.Join(folder, ".*")); len(parts) > 0 {
		t.Errorf("left behind: %v", parts)
	}
}

func TestFoldersThatDoNotWork(t *testing.T) {
	folder := t.TempDir()
	place := func(name string) string { return filepath.Join(folder, name) }
	os.Mkdir(place("real"), 0o755)
	os.Symlink(place("real"), place("link"))
	os.Symlink(place("nowhere"), place("dangling"))
	os.WriteFile(place("file"), nil, 0o600)
	os.Mkdir(place("closed"), 0o500)
	if path, err := saveNew(place("link"), []byte("x"), time.Now()); err != nil || !strings.HasPrefix(path, place("link")) {
		t.Error("a link to a folder:", path, err)
	}
	for name, want := range map[string]string{"dangling": "is no folder", "file": "is no folder", "file/in": "is no folder",
		"closed": "cannot be written to", "closed/in": "cannot be written to"} {
		if os.Getuid() == 0 && strings.HasPrefix(name, "closed") {
			continue
		}
		if _, err := saveNew(place(name), []byte("x"), time.Now()); err == nil || !strings.Contains(err.Error(), want) {
			t.Errorf("%s: %v", name, err)
		}
	}
	if _, err := os.Lstat(place("nowhere")); err == nil {
		t.Error("a link that led nowhere was filled in")
	}
	if _, err := saveNew("Pictures", []byte("x"), time.Now()); err == nil {
		t.Error("a folder that depends on where the program runs")
	}
}

func TestAFullDiskLeavesNothing(t *testing.T) {
	// A limit on the size of files fails in the middle of one, as a full disk does.
	var before syscall.Rlimit
	syscall.Getrlimit(syscall.RLIMIT_FSIZE, &before)
	syscall.Setrlimit(syscall.RLIMIT_FSIZE, &syscall.Rlimit{Cur: 1000, Max: before.Max})
	defer syscall.Setrlimit(syscall.RLIMIT_FSIZE, &before)
	folder := t.TempDir()
	old := filepath.Join(folder, "old.png")
	os.WriteFile(old, []byte("old"), 0o600)
	if _, err := saveNew(folder, make([]byte, 5000), time.Now()); err == nil {
		t.Error("no error")
	}
	if _, err := saveOver(old, make([]byte, 5000)); err == nil {
		t.Error("no error")
	}
	entries, _ := os.ReadDir(folder)
	if data, _ := os.ReadFile(old); string(data) != "old" || len(entries) != 1 {
		t.Errorf("%q, and %v", data, entries)
	}
	if err := reason("/x", &os.PathError{Op: "write", Path: "/x", Err: syscall.ENOSPC}); !strings.Contains(err.Error(), "no room left") {
		t.Error(err)
	}
}

func TestOverAnOldPicture(t *testing.T) {
	folder := t.TempDir()
	old, link := filepath.Join(folder, "old.png"), filepath.Join(folder, "link.png")
	os.WriteFile(old, []byte("what was covered"), 0o644)
	os.Symlink(old, link)
	path, err := saveOver(link, []byte("new"))
	if err != nil || path != old {
		t.Fatal(path, err)
	}
	facts, _ := os.Lstat(old)
	if data, _ := os.ReadFile(old); string(data) != "new" || facts.Mode() != private {
		t.Errorf("%q %v", data, facts.Mode())
	}
	if facts, _ := os.Lstat(link); facts.Mode()&os.ModeSymlink == 0 {
		t.Error("the link is gone, and the old picture stays")
	}
	for _, name := range []string{"gone.png", "."} {
		if _, err := saveOver(filepath.Join(folder, name), nil); err == nil {
			t.Error(name, "was written")
		}
	}
}

func TestWithoutAClipboard(t *testing.T) {
	folder := t.TempDir()
	patience = 300 * time.Millisecond
	defer func() { patience = 5 * time.Second }()
	for _, script := range []string{"exit 1", "exec sleep 20", "cat > /dev/null; exit 3"} {
		withClipboard(t, script)
		kept := keep("new", bytes.NewReader(ppm(300, 300)), "0,0,300,300", folder)
		if kept.unsaved != nil || kept.uncopied == nil {
			t.Errorf("%s: %+v", script, kept)
		}
	}
	t.Setenv("PATH", t.TempDir())
	if kept := keep("new", bytes.NewReader(ppm(3, 3)), "0,0,3,3", folder); kept.unsaved != nil || kept.uncopied == nil {
		t.Errorf("no wl-copy: %+v", kept)
	}
	// Without a folder it can still be pasted.
	clipboard := withClipboard(t, "cat > pasted")
	kept := keep("new", bytes.NewReader(ppm(3, 3)), "0,0,3,3", "/proc/none")
	if data, _ := os.ReadFile(filepath.Join(clipboard, "pasted")); kept.unsaved == nil || kept.uncopied != nil || len(data) == 0 {
		t.Errorf("%+v, pasted %d bytes", kept, len(data))
	}
}

// bus reads made-up messages.
type bus []*dbus.Message

func (b *bus) Read() (*dbus.Message, error) {
	if len(*b) == 0 {
		return nil, errors.New("the bus is gone")
	}
	m := (*b)[0]
	*b = (*b)[1:]
	return m, nil
}

func TestOnlyTheClickOnItsNoticeOpensIt(t *testing.T) {
	said := func(sender, member string, signature string, body ...any) *dbus.Message {
		return &dbus.Message{Type: dbus.Signal, Sender: sender, Interface: noticesName, Member: member, Signature: signature, Body: body}
	}
	click := said(":1.5", "ActionInvoked", "us", uint32(7), "default")
	for name, one := range map[string]struct {
		messages bus
		want     bool
	}{
		"clicked":            {bus{click}, true},
		"another one's":      {bus{said(":1.5", "ActionInvoked", "us", uint32(8), "default")}, false},
		"by another program": {bus{said(":1.6", "ActionInvoked", "us", uint32(7), "default")}, false},
		"another form":       {bus{said(":1.5", "ActionInvoked", "s", "default")}, false},
		"closed first":       {bus{said(":1.5", "NotificationClosed", "uu", uint32(7), uint32(2)), click}, false},
		"another closed":     {bus{said(":1.5", "NotificationClosed", "uu", uint32(8), uint32(2)), click}, true},
	} {
		if got := wasClicked(&one.messages, ":1.5", 7); got != one.want {
			t.Errorf("%s: %v", name, got)
		}
	}
}

func TestWords(t *testing.T) {
	no := errors.New("there is no room left on the disk for /p")
	for _, one := range []struct {
		kept outcome
		want string
	}{
		{outcome{path: "/p/a.png"}, "Picture saved and copied: a.png is in /p."},
		{outcome{path: "/p/a.png", uncopied: no}, "Picture saved: a.png is in /p. It could not be copied."},
		{outcome{unsaved: no}, "Picture not saved: there is no room left on the disk for /p. It is copied, and can be pasted."},
		{outcome{unsaved: no, uncopied: no}, "No picture: there is no room left on the disk for /p."},
	} {
		if title, text := words(one.kept); title+": "+text != one.want {
			t.Errorf("%s: %s", title, text)
		}
	}
}

func FuzzReadPart(f *testing.F) {
	f.Add(ppm(20, 10), "1,2,3,4")
	f.Add([]byte("P6\n30000 8000\n255\n"), "0,0,30000,8000")
	f.Fuzz(func(t *testing.T, data []byte, part string) {
		area, err := parsePart(part)
		if err != nil || area.Dx()*area.Dy() > 1<<22 {
			return
		}
		if picture, err := readPart(bytes.NewReader(data), area); err == nil && picture.Bounds().Size() != area.Size() {
			t.Error(picture.Bounds(), area)
		}
	})
}

func BenchmarkPacked(b *testing.B) {
	picture, _ := readPart(bytes.NewReader(ppm(3840, 2160)), image.Rect(0, 0, 3840, 2160))
	for b.Loop() {
		packed(picture)
	}
}
