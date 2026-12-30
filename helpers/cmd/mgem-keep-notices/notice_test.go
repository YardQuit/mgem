// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"image/color"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"testing"
	"time"
	"unicode/utf8"
)

func TestClean(t *testing.T) {
	for given, want := range map[string]string{
		"  a \t b ":                        "a b",
		"a\r\nb\rc\u2028d":                 "a\nb\nc\nd",
		"a\n\n\n\nb\n\n":                   "a\n\nb",
		"a\x00\x1b[31m\u202eb\u200b\u2066": "a[31mb",
		"a\xffb":                           "ab",
		"a\u3164\u2800\U000e0041":          "a",
		"e\u0301\u0301\u0301\u0301\u0301":  "e\u0301\u0301\u0301",
		"<img src='http://x/'> &amp;":      "<img src='http://x/'> &amp;",
		"räksmörgås 日本 🙂":                  "räksmörgås 日本 🙂",
		"1\n2\n3\n4\n5\n6":                 "1\n2\n3\n4\n5 6…",
	} {
		if got := clean(given, 30, 5); got != want {
			t.Errorf("%q: %q, not %q", given, got, want)
		}
	}
	if got := clean("one\ntwo", 30, 1); got != "one two" {
		t.Errorf("on one line: %q", got)
	}
	long := clean(strings.Repeat("å", 1<<20), 30, 5)
	if utf8.RuneCountInString(long) != 30 || !strings.HasSuffix(long, "…") {
		t.Errorf("a long text: %q", long)
	}
	if got := clean(strings.Repeat("\n", 1000)+"a", 200, 1); got != "a" {
		t.Errorf("after much that is empty: %q", got)
	}
}

func TestSource(t *testing.T) {
	for given, want := range map[string]string{
		"mail-unread":                      "mail-unread",
		"/usr/share/a b.png":               "/usr/share/a b.png",
		"/usr/../etc/x.png":                "/etc/x.png",
		"file:///tmp/a%20b.png":            "/tmp/a b.png",
		"file://localhost/tmp/a":           "/tmp/a",
		"file://server/share/a":            "",
		"file:a":                           "",
		"http://example.org/a.png":         "",
		"data:image/png;base64,AA":         "",
		"../a":                             "",
		"a/b":                              "",
		"":                                 "",
		"/" + strings.Repeat("a", maxPath): "",
		"file:///a%00b":                    "",
	} {
		if got := source(given); got != want {
			t.Errorf("%.40q: %q, not %q", given, got, want)
		}
	}
}

func TestWait(t *testing.T) {
	for asked, want := range map[int32]int{-1: 7, -100: 7, 0: 30, 1: 3, 3000: 3, 12000: 12, 1 << 30: 30} {
		if got := wait(asked); got != want {
			t.Errorf("%d: %d, not %d", asked, got, want)
		}
	}
}

func TestActions(t *testing.T) {
	got := actions([]string{"a", "A", "none", "", "default", "", strings.Repeat("k", maxKey+1), "Long", "b", "B", "c", "C", "d", "D", "odd"})
	if !slices.Equal(got, []action{{"a", "A"}, {"default", ""}, {"b", "B"}, {"c", "C"}}) {
		t.Errorf("%q", got)
	}
}

func hint(width, height, stride int32, alpha bool, bits, channels int32, size int) any {
	return []any{width, height, stride, alpha, bits, channels, make([]byte, size)}
}

func TestPicturesThatLie(t *testing.T) {
	for name, given := range map[string]any{
		"no picture":              "x",
		"too few parts":           []any{int32(1)},
		"other types":             []any{"1", "1", "4", true, int32(8), int32(4), []byte("rgba")},
		"larger than its data":    hint(20000, 20000, 80000, true, 8, 4, 64),
		"wide":                    hint(maxSide+1, 1, 4*(maxSide+1), true, 8, 4, 4*(maxSide+1)),
		"a side of nothing":       hint(0, 1, 4, true, 8, 4, 4),
		"a side below nothing":    hint(-1, -1, 4, true, 8, 4, 4),
		"rows into each other":    hint(2, 2, 4, true, 8, 4, 64),
		"rows far apart":          hint(1, 2, 0x7fffffff, true, 8, 4, 64),
		"16 bits":                 hint(1, 1, 8, true, 16, 4, 8),
		"opacity and no room":     hint(1, 1, 3, true, 8, 3, 3),
		"one byte short":          hint(2, 2, 8, true, 8, 4, 15),
		"five channels, opaque":   hint(1, 1, 5, false, 8, 5, 5),
		"rows that go beyond all": hint(1, 4096, 0x7ffff000, false, 8, 3, 64),
	} {
		if pointsIn(given) != nil {
			t.Errorf("%s was taken", name)
		}
	}
	// The end of the last row may be missing.
	if pointsIn(hint(1, 2, 8, true, 8, 4, 12)) == nil {
		t.Error("one in order was refused")
	}
}

func TestSmaller(t *testing.T) {
	p := &points{width: 200, height: 100, stride: 604, channels: 3, data: make([]byte, 604*100)}
	for y := range 100 {
		for x := 100; x < 200; x++ {
			p.data[y*604+3*x] = 200
		}
	}
	small := p.smaller()
	if size := small.Rect.Size(); size.X != 96 || size.Y != 48 {
		t.Fatalf("it is %v", size)
	}
	if left, right := small.At(0, 0), small.At(95, 47); left != (color.NRGBA{A: 255}) || right != (color.NRGBA{R: 200, A: 255}) {
		t.Errorf("%v and %v", left, right)
	}
	// What cannot be seen does not darken the rest.
	p = &points{width: 1, height: 1000, stride: 4, channels: 4, data: make([]byte, 4000)}
	for y := 0; y < 1000; y += 2 {
		copy(p.data[4*y:], []byte{250, 250, 250, 255})
	}
	small = p.smaller()
	if size := small.Rect.Size(); size.X != 1 || size.Y != 96 {
		t.Fatalf("a line is %v", size)
	}
	if one := small.NRGBAAt(0, 50); one.R != 250 || one.A < 100 || one.A > 150 {
		t.Errorf("%v", one)
	}
}

// making returns pictures with a program in the place of icons.py, which gets the folder, "files" and the source.
func making(t *testing.T, script string) *pictures {
	folder := t.TempDir()
	path := filepath.Join(folder, "reader")
	if err := os.WriteFile(path, []byte("#!/bin/sh\n"+script), 0o755); err != nil {
		t.Fatal(err)
	}
	p := newPictures(filepath.Join(folder, "pictures"), "")
	p.reader = []string{path}
	return p
}

func TestPictureFiles(t *testing.T) {
	name := strings.Repeat("0", 64) + "-9x9.png"
	p := making(t, `[ "$1$2" = /good ] && echo "`+name+` " || { [ "$1" = themed ] && echo "`+name+` themed"; }`)
	one := &points{width: 1, height: 1, stride: 4, channels: 4, data: []byte("rgba")}
	for _, check := range []struct {
		look    drawing
		picture bool
		themed  bool
	}{
		{drawing{points: one, sources: []string{"/good"}}, true, false},
		{drawing{sources: []string{"/bad", "none", "/good"}}, true, false},
		{drawing{sources: []string{"/bad", "themed", "/good"}}, true, true},
		{drawing{sources: []string{"/bad", "none"}}, false, false},
	} {
		if picture, themed := p.make(check.look); (picture != "") != check.picture || themed != check.themed {
			t.Errorf("%v: %q, %v", check.look.sources, picture, themed)
		}
	}
	for _, said := range []string{"../../x.png", "", "x", name + "x"} {
		if got := making(t, "echo '"+said+"'").read("a"); got != "" {
			t.Errorf("%q was believed: %q", said, got)
		}
	}
}

func TestTidy(t *testing.T) {
	p := making(t, "")
	one, err := p.write((&points{width: 1, height: 1, stride: 4, channels: 4, data: []byte("rgba")}).smaller())
	two, _ := p.write((&points{width: 1, height: 1, stride: 4, channels: 4, data: []byte("RGBA")}).smaller())
	if err != nil || one == two {
		t.Fatal(one, two, err)
	}
	os.WriteFile(filepath.Join(p.folder, "letter.txt"), nil, 0o600)
	left := func() int { entries, _ := os.ReadDir(p.folder); return len(entries) }
	if p.tidy(nil, time.Now()); left() != 3 {
		t.Error("new ones are gone")
	}
	if p.tidy(map[string]bool{one: true}, time.Now().Add(time.Hour)); left() != 2 {
		t.Errorf("%d are left", left())
	}
	if facts, err := os.Stat(filepath.Join(p.folder, one)); err != nil || facts.Mode().Perm() != 0o600 {
		t.Error("the one in use is gone, or others can read it")
	}
}

func TestPicturesThatWait(t *testing.T) {
	p := making(t, `echo x >> "$0.runs"; while [ ! -e "$0.go" ]; do sleep 0.01; done`)
	for id := range 50 {
		p.want(&notice{ID: uint32(id), Name: "Slow"}, drawing{sources: []string{"/slow"}})
	}
	if len(p.jobs) > maxWaitingOne {
		t.Errorf("one program has %d waiting", len(p.jobs))
	}
	p.want(&notice{ID: 99, Name: "Mail"}, drawing{sources: []string{"/face"}})
	p.lock.Lock()
	if p.of["Mail"] != 1 {
		t.Error("there is no room for another program")
	}
	p.lock.Unlock()
	os.WriteFile(p.reader[0]+".go", nil, 0o600)
	for end := time.Now().Add(5 * time.Second); ; time.Sleep(10 * time.Millisecond) {
		p.lock.Lock()
		left := len(p.of)
		p.lock.Unlock()
		if left == 0 {
			break
		}
		if time.Now().After(end) {
			t.Fatal("what is done still counts")
		}
	}
	if runs, _ := os.ReadFile(p.reader[0] + ".runs"); strings.Count(string(runs), "x") != maxWaitingOne+1 {
		t.Errorf("read %d times", strings.Count(string(runs), "x"))
	}
}

func TestDrop(t *testing.T) {
	p := making(t, "")
	name, err := p.write((&points{width: 1, height: 1, stride: 4, channels: 4, data: []byte("rgba")}).smaller())
	os.WriteFile(filepath.Join(p.folder, "letter.txt"), nil, 0o600)
	p.drop(name)
	p.drop("letter.txt")
	if left, _ := os.ReadDir(p.folder); err != nil || len(left) != 1 || left[0].Name() != "letter.txt" {
		t.Errorf("%v, %v", left, err)
	}
}
