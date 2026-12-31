// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"bytes"
	"errors"
	"fmt"
	"image"
	"image/png"
	"io/fs"
	"os"
	"os/exec"
	"os/signal"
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
	kept := keep("new", bytes.NewReader(ppm(200, 100)), "200,100", "33,5,121,95", folder, "", true)
	if kept.unsaved != nil || kept.uncopied != nil {
		t.Fatal(kept)
	}
	data, _ := os.ReadFile(kept.path)
	pasted, _ := os.ReadFile(filepath.Join(clipboard, "pasted"))
	asked, _ := os.ReadFile(filepath.Join(clipboard, "asked"))
	if string(asked) != "--type image/png\n" || !bytes.Equal(data, pasted) {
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
	for name, one := range map[string]struct{ data, part, size string }{
		"smaller than it was to be": {strings.Replace(good, "20 10", "20 9", 1), "0,0,5,5", "20,10"},
		"larger":                    {good, "0,0,5,5", "20,9"},
		"no word on the size":       {good, "0,0,5,5", " "},
		"more words on the size":    {good, "0,0,5,5", "20,10,1"},

		"empty":              {"", "0,0,1,1", ""},
		"another kind":       {"P5" + good[2:], "0,0,1,1", ""},
		"16 bits":            {strings.Replace(good, "255", "65535", 1), "0,0,1,1", ""},
		"too short":          {good[:len(good)-1], "0,0,20,10", ""},
		"no size":            {"P6\n0 10\n255\n", "0,0,1,1", ""},
		"less than none":     {"P6\n-20 -10\n255\n", "0,0,1,1", ""},
		"a size without it":  {"P6\n30000 8000\n255\nabc", "0,0,30000,8000", ""},
		"too large":          {"P6\n32768 32768\n255\n", "0,0,1,1", ""},
		"beyond the numbers": {"P6\n99999999999999999999 1\n255\n", "0,0,1,1", ""},
		"a part outside":     {good, "10,0,11,10", ""},
		"a part of nothing":  {good, "1,1,0,5", ""},
		"a part before it":   {good, "-1,0,5,5", ""},
		"more in the part":   {good, "0,0,5,5,5", ""},
		"words in the part":  {good, "0,0,5,5 x", ""},
		"no part":            {good, "", ""},
	} {
		if one.size == "" {
			// What the picture says itself.
			var width, height int
			fmt.Sscanf(one.data, "P6 %d %d", &width, &height)
			one.size = fmt.Sprintf("%d,%d", width, height)
		}
		if picture, err := cut(strings.NewReader(one.data), one.size, one.part); err == nil {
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
	path, err := saveNew(place("link"), []byte("x"), time.Now())
	if err != nil || !strings.HasPrefix(path, place("link")) {
		t.Error("a link to a folder:", path, err)
	}
	for name, want := range map[string]string{"dangling": "is no folder", "file": "is no folder",
		"file/in": "is no folder",
		"closed":  "cannot be written to", "closed/in": "cannot be written to"} {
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
	folder, held := t.TempDir(), filepath.Join(t.TempDir(), "held.png")
	old := filepath.Join(folder, "old.png")
	os.WriteFile(old, []byte("old"), 0o600)
	os.WriteFile(held, make([]byte, 5<<20), 0o600)
	// A limit on the size of files fails in the middle of one, as a full disk does. It is no smaller, as the log that
	// "go test" keeps of the files that are opened has to go on.
	var before syscall.Rlimit
	syscall.Getrlimit(syscall.RLIMIT_FSIZE, &before)
	syscall.Setrlimit(syscall.RLIMIT_FSIZE, &syscall.Rlimit{Cur: 4 << 20, Max: before.Max})
	defer syscall.Setrlimit(syscall.RLIMIT_FSIZE, &before)
	if _, err := saveHeld(folder, held); err == nil {
		t.Error("a copy that was cut short counts as saved")
	}
	if _, err := saveNew(folder, make([]byte, 5<<20), time.Now()); err == nil {
		t.Error("no error")
	}
	if _, _, err := saveOver(folder, old, make([]byte, 5<<20), time.Now()); err == nil {
		t.Error("no error")
	}
	entries, _ := os.ReadDir(folder)
	if data, _ := os.ReadFile(old); string(data) != "old" || len(entries) != 1 {
		t.Errorf("%q, and %v", data, entries)
	}
	full := &os.PathError{Op: "write", Path: "/x", Err: syscall.ENOSPC}
	if err := reason("/x", full); !strings.Contains(err.Error(), "no room left") {
		t.Error(err)
	}
}

func TestOverAnOldPicture(t *testing.T) {
	folder := t.TempDir()
	old, link := filepath.Join(folder, "old.png"), filepath.Join(folder, "link.png")
	os.WriteFile(old, []byte("what was covered"), 0o644)
	os.Symlink(old, link)
	path, _, err := saveOver(folder, link, []byte("new"), time.Now())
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
}

func TestWithoutAnOldPictureThereIsANewOne(t *testing.T) {
	folder := filepath.Join(t.TempDir(), "shots")
	for n, old := range []string{"", filepath.Join(folder, "gone.png"), "/none/gone.png", filepath.Dir(folder), folder} {
		path, stays, err := saveOver(folder, old, []byte("new"), time.Now())
		if err != nil || stays != nil || !strings.HasPrefix(path, folder+"/screenshot_") {
			t.Errorf("%q: %q, %v, %v", old, path, stays, err)
		}
		if files, _ := os.ReadDir(folder); len(files) != n+1 {
			t.Errorf("%q: there are %d files", old, len(files))
		}
	}
}

func TestWhichPictureIsReplaced(t *testing.T) {
	for name, one := range map[string]struct {
		folder, path string // what mgem-screenshot is given
		stays        bool   // whether the picture at the end of path is another one's
	}{
		"one of the folder":             {"shots", "shots/one.png", false},
		"in a folder of it":             {"shots", "shots/in/two.png", false},
		"a link to it in the folder":    {"shots", "shots/inner.png", false},
		"a link to it from elsewhere":   {"shots", "elsewhere/into.png", false},
		"the folder is a link":          {"linked", "shots/one.png", false},
		"the folder is one, and used":   {"linked", "linked/one.png", false},
		"elsewhere":                     {"shots", "elsewhere/only.png", true},
		"a link in the folder to there": {"shots", "shots/outer.png", true},
		"a linked folder in the folder": {"shots", "shots/away/only.png", true},
		"up and out of the folder":      {"shots", "shots/../elsewhere/only.png", true},
		"a folder with a longer name":   {"shots", "shots2/only.png", true},
		"no folder yet":                 {"none", "elsewhere/only.png", true},
	} {
		top := t.TempDir()
		at := func(name string) string { return top + "/" + name }
		for _, folder := range []string{"shots/in", "shots2", "elsewhere"} {
			os.MkdirAll(at(folder), 0o700)
		}
		for _, file := range []string{"shots/one.png", "shots/in/two.png", "shots2/only.png", "elsewhere/only.png"} {
			os.WriteFile(at(file), []byte("as it was"), 0o600)
		}
		for link, to := range map[string]string{"shots/inner.png": "shots/one.png", "elsewhere/into.png": "shots/one.png",
			"linked": "shots", "shots/outer.png": "elsewhere/only.png", "shots/away": "elsewhere"} {
			os.Symlink(at(to), at(link))
		}
		saved, stays, err := saveOver(at(one.folder), at(one.path), []byte("covered"), time.Now())
		if err != nil || stays != nil {
			t.Errorf("%s: %v", name, err)
			continue
		}
		old, _ := os.ReadFile(at(one.path))
		if stays := string(old) == "as it was"; stays != one.stays {
			t.Errorf("%s: it is %q", name, old)
		}
		new, _ := os.ReadFile(saved)
		if isNew := strings.HasPrefix(saved, at(one.folder)+"/screenshot_"); string(new) != "covered" || isNew != one.stays {
			t.Errorf("%s: saved as %s with %q", name, saved, new)
		}
	}
}

func TestAnotherKindBecomesAPNG(t *testing.T) {
	folder := t.TempDir()
	at := func(name string) string { return filepath.Join(folder, name) }
	for name, one := range map[string]struct {
		saved string
		goes  bool // whether the old one is taken away
	}{
		"a.jpg": {"a.png", true}, "b.JPEG": {"b_2.png", true}, "D.PNG": {"D.PNG", true},
		// These can have more in them than one picture.
		"moving.gif": {"moving.png", false}, "e.svg": {"e.png", false}, "f.tiff": {"f.png", false},
		"g.webp": {"g.png", false}, "c": {"c.png", false},
	} {
		os.WriteFile(at("b.png"), []byte("another"), 0o600)
		os.WriteFile(at(name), []byte("old"), 0o600)
		saved, stays, err := saveOver(folder, at(name), []byte("new"), time.Now())
		if err != nil || saved != at(one.saved) || (stays == nil) != one.goes {
			t.Errorf("%s: %s, %v, %v", name, saved, stays, err)
		}
		if data, _ := os.ReadFile(saved); string(data) != "new" {
			t.Errorf("%s: %q was saved", name, data)
		}
		if data, _ := os.ReadFile(at(name)); (string(data) == "old") == one.goes {
			t.Errorf("%s: it is %q", name, data)
		}
	}
	if data, _ := os.ReadFile(at("b.png")); string(data) != "another" {
		t.Errorf("another picture was replaced: %q", data)
	}
}

func TestAJPEGStaysWhenThereIsNoRoom(t *testing.T) {
	folder := t.TempDir()
	old := filepath.Join(folder, "old.jpg")
	os.WriteFile(old, []byte("old"), 0o600)
	var was syscall.Rlimit
	syscall.Getrlimit(syscall.RLIMIT_FSIZE, &was)
	signal.Ignore(syscall.SIGXFSZ)
	defer signal.Reset(syscall.SIGXFSZ)
	syscall.Setrlimit(syscall.RLIMIT_FSIZE, &syscall.Rlimit{Cur: 4 << 20, Max: was.Max})
	_, _, err := saveOver(folder, old, make([]byte, 5<<20), time.Now())
	syscall.Setrlimit(syscall.RLIMIT_FSIZE, &was)
	files, _ := os.ReadDir(folder)
	if data, _ := os.ReadFile(old); err == nil || string(data) != "old" || len(files) != 1 {
		t.Errorf("%v, %q, %d files", err, data, len(files))
	}
}

func TestAnOldPictureDoesNotStayInTheClipboard(t *testing.T) {
	patience = 300 * time.Millisecond
	defer func() { patience = 5 * time.Second }()
	folder := t.TempDir()
	old := filepath.Join(folder, "old.png")
	for _, one := range []struct{ script, want string }{
		{`[ "$1" = --clear ] && rm pasted`, "the clipboard is empty now"},
		{`[ "$1" = --clear ] && exec rm pasted; exec sleep 20`, "the clipboard is empty now"},
		{"exit 1", "may still have the picture as it was"},
		{"exec sleep 20", "may still have the picture as it was"},
	} {
		os.WriteFile(old, []byte("as it was"), 0o600)
		clipboard := withClipboard(t, one.script)
		os.WriteFile(filepath.Join(clipboard, "pasted"), []byte("as it was"), 0o600)
		kept := keep("over", bytes.NewReader(ppm(3, 3)), "3,3", "0,0,3,3", folder, old, true)
		if kept.path != old || kept.uncopied == nil || !strings.Contains(kept.uncopied.Error(), one.want) {
			t.Errorf("%s: %+v", one.script, kept)
		}
		_, err := os.Stat(filepath.Join(clipboard, "pasted"))
		if emptied := err != nil; emptied != strings.Contains(one.want, "empty") {
			t.Errorf("%s: emptied is %v", one.script, emptied)
		}
	}
	// A new picture covers nothing, and what was copied before it is none of its business.
	clipboard := withClipboard(t, `echo "$1" >> asked; exit 1`)
	keep("new", bytes.NewReader(ppm(3, 3)), "3,3", "0,0,3,3", folder, "", true)
	if asked, _ := os.ReadFile(filepath.Join(clipboard, "asked")); string(asked) != "--type\n" {
		t.Errorf("asked for %q", asked)
	}
}

func TestADamagedPictureReplacesNothing(t *testing.T) {
	clipboard := withClipboard(t, "cat > pasted")
	folder := t.TempDir()
	old := filepath.Join(folder, "old.png")
	os.WriteFile(old, []byte("good"), 0o600)
	kept := keep("over", bytes.NewReader(ppm(16, 4)), "17,4", "0,0,16,4", folder, old, true)
	if data, _ := os.ReadFile(old); kept.unsaved == nil || string(data) != "good" {
		t.Errorf("%+v, and the file has %q", kept, data)
	}
	if _, err := os.Stat(filepath.Join(clipboard, "pasted")); err == nil {
		t.Error("it was copied")
	}
}

func TestOneWaitsAtATime(t *testing.T) {
	t.Setenv("XDG_RUNTIME_DIR", t.TempDir())
	// Another run of this very program, and one of another.
	mine, _ := os.Executable()
	same := exec.Command(mine, "-test.run=^TestWaiting$")
	same.Env = append(os.Environ(), "WAITS=1")
	another := exec.Command("sleep", "20")
	for command, ends := range map[*exec.Cmd]bool{same: true, another: false} {
		if err := command.Start(); err != nil {
			t.Fatal(err)
		}
		ended := make(chan bool, 1)
		go func() { command.Wait(); ended <- true }()
		waits := filepath.Join(os.Getenv("XDG_RUNTIME_DIR"), "mgem-keep-picture.waits")
		os.WriteFile(waits, fmt.Append(nil, command.Process.Pid, " and more\n"), 0o600)
		if err := takeOver(); err != nil {
			t.Fatal(err)
		}
		if noted, _ := os.ReadFile(waits); string(noted) != fmt.Sprintln(os.Getpid()) {
			t.Errorf("%q is noted", noted)
		}
		select {
		case <-ended:
			if !ends {
				t.Error("another program was ended")
			}
		case <-time.After(700 * time.Millisecond):
			if ends {
				t.Error("the older one still waits")
			}
			command.Process.Kill()
		}
	}
}

// TestWaiting is the older one of TestOneWaitsAtATime.
func TestWaiting(t *testing.T) {
	if os.Getenv("WAITS") != "" {
		time.Sleep(20 * time.Second)
	}
}

func TestWithoutAClipboard(t *testing.T) {
	folder := t.TempDir()
	patience = 300 * time.Millisecond
	defer func() { patience = 5 * time.Second }()
	for _, script := range []string{"exit 1", "exec sleep 20", "cat > /dev/null; exit 3"} {
		withClipboard(t, script)
		kept := keep("new", bytes.NewReader(ppm(300, 300)), "300,300", "0,0,300,300", folder, "", true)
		if kept.unsaved != nil || kept.uncopied == nil {
			t.Errorf("%s: %+v", script, kept)
		}
	}
	t.Setenv("PATH", t.TempDir())
	kept := keep("new", bytes.NewReader(ppm(3, 3)), "3,3", "0,0,3,3", folder, "", true)
	if kept.unsaved != nil || kept.uncopied == nil {
		t.Errorf("no wl-copy: %+v", kept)
	}
	// Without a folder it can still be pasted.
	clipboard := withClipboard(t, "cat > pasted")
	kept = keep("new", bytes.NewReader(ppm(3, 3)), "3,3", "0,0,3,3", "/proc/none", "", true)
	data, _ := os.ReadFile(filepath.Join(clipboard, "pasted"))
	if kept.unsaved == nil || kept.uncopied != nil || len(data) == 0 {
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

func TestAFileIsCopiedByItsPlace(t *testing.T) {
	copied := filepath.Join(t.TempDir(), "copied")
	withClipboard(t, `echo "$@" > `+copied+`; cat >> `+copied)
	if err := copyFile("/p/a b/ö%#.gif"); err != nil {
		t.Fatal(err)
	}
	data, _ := os.ReadFile(copied)
	if want := "--type text/uri-list\nfile:///p/a%20b/%C3%B6%25%23.gif\r\n"; string(data) != want {
		t.Errorf("%q", data)
	}
}

func TestWhatIsPlayed(t *testing.T) {
	folder, other := t.TempDir(), t.TempDir()
	write := func(path, data string) string {
		if err := os.WriteFile(path, []byte(data), 0o600); err != nil {
			t.Fatal(err)
		}
		return path
	}
	copied := filepath.Join(other, "copy")
	// Two pictures of one point, for 1 and 0.23 seconds.
	const head, one = "GIF89a\x01\x00\x01\x00\x80\x00\x00\x00\x00\x00\xff\xff\xff", "\x00\x00,\x00\x00\x00\x00\x01\x00\x01\x00\x00\x02\x02D\x01\x00"
	const film = head + "!\xf9\x04\x00\x64\x00" + one + "!\xf9\x04\x00\x17\x00" + one + ";"
	good := write(filepath.Join(folder, "a.gif"), film)
	link := filepath.Join(other, "to.gif")
	os.Symlink(good, link)
	for _, path := range []string{good, link} {
		if length, size, err := takeRecording(folder, path, copied); err != nil || length != 1230*time.Millisecond || size != int64(len(film)) {
			t.Error(path, length, size, err)
		}
		// What is shown is what was looked at, also when something else has taken its place.
		write(good, "<svg/>")
		if data, _ := os.ReadFile(copied); string(data) != film {
			t.Errorf("copied: %q", data)
		}
		write(good, film)
		os.Remove(copied)
	}
	if length, size, err := takeRecording(folder, good, ""); err != nil || length != 1230*time.Millisecond || size != int64(len(film)) {
		t.Error("without a copy:", length, size, err)
	}
	elsewhere := write(filepath.Join(other, "b.gif"), "GIF89a")
	out, pipe := filepath.Join(folder, "out.gif"), filepath.Join(folder, "pipe.gif")
	os.Symlink(elsewhere, out)
	if err := syscall.Mkfifo(pipe, 0o600); err != nil {
		t.Fatal(err)
	}
	huge := write(filepath.Join(folder, "huge.gif"), "GIF89a")
	if err := os.Truncate(huge, 2*largest+1); err != nil {
		t.Fatal(err)
	}
	for _, path := range []string{write(filepath.Join(folder, "svg.gif"), "<svg xmlns='http://www.w3.org/2000/svg'/>"),
		write(filepath.Join(folder, "short.gif"), "GIF8"), write(filepath.Join(folder, "old.gif"), "GIF87a"),
		elsewhere, out, pipe, huge, folder, folder + "/none.gif", "",
		folder + "/../" + filepath.Base(other) + "/b.gif"} {
		if _, _, err := takeRecording(folder, path, copied); err == nil {
			t.Error("played:", path)
		}
		if _, err := os.Lstat(copied); err == nil {
			t.Error("a copy is left:", path)
		}
	}
	write(copied, "theirs")
	if _, _, err := takeRecording(folder, good, copied); err == nil {
		t.Error("written over")
	}
}

func TestOnlyTheClickOnItsNoticeOpensIt(t *testing.T) {
	said := func(sender, member string, signature string, body ...any) *dbus.Message {
		return &dbus.Message{Type: dbus.Signal, Sender: sender, Interface: noticesName, Member: member,
			Signature: signature, Body: body}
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

func TestOneThatIsHeldIsOnlyWritten(t *testing.T) {
	clipboard := withClipboard(t, `echo "$@" >> asked; cat > pasted`)
	runtime, folder := t.TempDir(), filepath.Join(t.TempDir(), "Pictures", "Screenshots")
	t.Setenv("XDG_RUNTIME_DIR", runtime)
	memory := filepath.Join(runtime, "mgem-screenshot.abc123", "taken")
	os.MkdirAll(memory, 0o700)
	kept := keep("new", bytes.NewReader(ppm(30, 20)), "30,20", "0,0,9,8", memory, "", false)
	if kept.unsaved != nil || filepath.Dir(kept.path) != memory {
		t.Fatal(kept)
	}
	if facts, _ := os.Stat(kept.path); facts.Mode() != private {
		t.Error(facts.Mode())
	}
	before, _ := os.ReadFile(kept.path)
	// Changed, it is held under its own name still.
	if again := keep("over", bytes.NewReader(ppm(30, 20)), "30,20", "0,0,5,5", memory, kept.path, false); again.path != kept.path || again.uncopied != nil {
		t.Errorf("%+v", again)
	}
	held, _ := os.ReadFile(kept.path)
	if bytes.Equal(before, held) {
		t.Error("it was not changed")
	}
	if _, err := os.Stat(filepath.Join(clipboard, "asked")); err == nil {
		t.Error("the clipboard was asked for something")
	}
	name := filepath.Base(kept.path)
	for _, want := range []string{name, strings.Replace(name, ".png", "_2.png", 1)} {
		saved, err := saveHeld(folder, kept.path)
		if data, _ := os.ReadFile(saved); err != nil || saved != filepath.Join(folder, want) || !bytes.Equal(data, held) {
			t.Error(saved, err, len(data))
		}
		if facts, _ := os.Stat(saved); facts.Mode() != private {
			t.Error(facts.Mode())
		}
	}
	// From the editor it gets the name of when it was taken too.
	saved, _, err := saveOver(folder, kept.path, []byte("new"), time.Now().Add(time.Hour))
	if want := filepath.Join(folder, strings.Replace(name, ".png", "_3.png", 1)); err != nil || saved != want {
		t.Error(saved, err)
	}
	// One that only lies in memory as well is named by the time, like all from elsewhere.
	share := filepath.Join(runtime, "gvfs", "share")
	os.MkdirAll(share, 0o700)
	os.WriteFile(share+"/holiday.png", []byte("old"), 0o600)
	if saved, _, err := saveOver(folder, share+"/holiday.png", []byte("new"), time.Now()); err != nil ||
		!strings.HasPrefix(filepath.Base(saved), "screenshot_") {
		t.Error(saved, err)
	}
	if err := copyKept(kept.path); err != nil {
		t.Error(err)
	}
	if pasted, _ := os.ReadFile(filepath.Join(clipboard, "pasted")); !bytes.Equal(pasted, held) {
		t.Errorf("%d bytes were copied", len(pasted))
	}
	for path, want := range map[string]string{"/proc/none": "", memory + "/none/x": "no such file"} {
		if saved, err := saveHeld(path, kept.path); want == "" && err == nil {
			t.Error("saved in", saved)
		}
		if err := copyKept(path + ".png"); err == nil {
			t.Error("copied", path)
		}
	}
	// A link in its place is not followed.
	os.Rename(kept.path, memory+"/real.png")
	os.Symlink(memory+"/real.png", kept.path)
	if err := copyKept(kept.path); err == nil {
		t.Error("a link was followed")
	}
}

func TestTheNewest(t *testing.T) {
	folder, elsewhere := t.TempDir(), t.TempDir()
	add := func(name string) string {
		path := filepath.Join(folder, name)
		if err := os.WriteFile(path, nil, 0o600); err != nil {
			t.Fatal(err)
		}
		return path
	}
	is := func(want string) {
		t.Helper()
		if got := newest(folder, "screenshot", ".png"); got != want {
			t.Errorf("%s, not %s", got, want)
		}
	}
	is("")
	for n := range 10_000 {
		add(fmt.Sprintf("screenshot_2025-01-01_%02d-%02d-%02d.png", n/3600, n/60%60, n%60))
	}
	last := add("screenshot_2026-05-04_10-00-00.png")
	begun := time.Now()
	is(last)
	if took := time.Since(begun); took > 200*time.Millisecond {
		t.Error("it took", took)
	}
	add("screenshot_2026-05-04_10-00-00_9.png")
	is(add("screenshot_2026-05-04_10-00-00_10.png"))
	// The one that was written last is an older one with something covered.
	add("screenshot_2025-01-01_00-00-00.png")
	for _, other := range []string{"screenshot_2027-01-01_10-00-00.gif", "screenshot_2027-01-01_10-00-00.png.part",
		"my_screenshot_2027-01-01_10-00-00.png", "screenshot_2027-01-01.png", "zoo.png", ".screenshot_2027-01-01_10-00-00.png",
		"recording_2027-01-01_10-00-00.png"} {
		add(other)
	}
	os.WriteFile(filepath.Join(elsewhere, "secret.png"), nil, 0o600)
	os.Symlink(filepath.Join(elsewhere, "secret.png"), filepath.Join(folder, "screenshot_2028-01-01_10-00-00.png"))
	os.Mkdir(filepath.Join(folder, "screenshot_2028-01-02_10-00-00.png"), 0o700)
	is(filepath.Join(folder, "screenshot_2026-05-04_10-00-00_10.png"))
	if got := newest(folder+"/none", "screenshot", ".png"); got != "" {
		t.Error(got)
	}
	linked := filepath.Join(elsewhere, "linked")
	os.Symlink(folder, linked)
	if got := newest(linked, "screenshot", ".png"); got != linked+"/screenshot_2026-05-04_10-00-00_10.png" {
		t.Error("in a folder that is a link:", got)
	}
}

func TestReasonNamesThePlace(t *testing.T) {
	t.Setenv("XDG_RUNTIME_DIR", "/run/me")
	for _, one := range []struct {
		err  error
		want string
	}{
		{syscall.ENOSPC, "there is no room left on the disk for /p"},
		{&fs.PathError{Op: "write", Path: "/p", Err: syscall.ENOSPC}, "there is no room left on the disk for /p"},
		{&fs.PathError{Op: "write", Path: "/run/meadow", Err: syscall.ENOSPC}, "there is no room left on the disk for /p"},
		{&fs.PathError{Op: "write", Path: "/run/me", Err: syscall.ENOSPC}, "there is no room left in /run/me, which is in memory"},
		{&fs.PathError{Op: "open", Path: "/run/me/x", Err: syscall.EACCES}, "/run/me cannot be written to"},
	} {
		if got := reason("/p", one.err).Error(); got != one.want {
			t.Error(got)
		}
	}
	if got := reason("/run/me/held", syscall.ENOSPC).Error(); got != "there is no room left in /run/me, which is in memory" {
		t.Error(got)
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
		{outcome{unsaved: no}, "Picture not saved: there is no room left on the disk for /p. " +
			"It is copied, and can be pasted."},
		{outcome{unsaved: no, uncopied: no}, "No picture: there is no room left on the disk for /p."},
		{outcome{recorded: true, path: "/p/a.gif"}, "Recording saved and copied: a.gif is in /p."},
		{outcome{recorded: true, path: "/p/a.gif", ended: "The screen was locked"},
			"Recording saved and copied: The screen was locked. a.gif is in /p."},
		{outcome{recorded: true, unsaved: no, uncopied: no}, "No recording: there is no room left on the disk for /p."},
	} {
		if title, text := words(one.kept); title+": "+text != one.want {
			t.Errorf("%s: %s", title, text)
		}
	}
}

// sizeOf returns the size that a PPM says it has.
func sizeOf(data []byte) image.Point {
	var size image.Point
	fmt.Fscanf(bytes.NewReader(data), "P6\n%d %d\n", &size.X, &size.Y)
	return size
}

func FuzzReadPart(f *testing.F) {
	f.Add(ppm(20, 10), "1,2,3,4")
	f.Add([]byte("P6\n30000 8000\n255\n"), "0,0,30000,8000")
	f.Fuzz(func(t *testing.T, data []byte, part string) {
		area, err := parsePart(part)
		if err != nil || area.Dx()*area.Dy() > 1<<22 {
			return
		}
		picture, err := readPart(bytes.NewReader(data), sizeOf(data), area)
		if err == nil && picture.Bounds().Size() != area.Size() {
			t.Error(picture.Bounds(), area)
		}
	})
}

func BenchmarkPacked(b *testing.B) {
	picture, _ := readPart(bytes.NewReader(ppm(3840, 2160)), image.Pt(3840, 2160), image.Rect(0, 0, 3840, 2160))
	for b.Loop() {
		packed(picture)
	}
}
