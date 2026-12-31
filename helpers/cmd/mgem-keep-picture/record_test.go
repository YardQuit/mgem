// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"bytes"
	"errors"
	"image"
	"image/gif"
	"io"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"testing"
	"time"

	"mgem/helpers/internal/film"
	"mgem/helpers/internal/wayland"
	"mgem/helpers/internal/whole"
)

// madeUp is a screen of 40 x 30 in one colour, with the answers of Hyprland and of the menu bar. Each step is
// what is so from one look at it to the next.
type madeUp struct {
	t     *testing.T
	steps []step
	asked int
	// taken is the step in which the newest picture was taken.
	taken step
	fails error
	said  []string
	// size is that of its pictures, when it is not the right one, and slow how long one takes.
	size image.Point
	slow time.Duration
}

type step struct {
	colour uint32
	facts  facts
	unseen bool
}

func (m *madeUp) now() step { return m.steps[min(m.asked, len(m.steps)-1)] }

func (m *madeUp) ask() facts {
	found := m.now().facts
	m.asked++
	return found
}
func (m *madeUp) Next(time.Time) (bool, error) {
	if m.fails != nil && m.asked >= len(m.steps) {
		return false, m.fails
	}
	time.Sleep(m.slow)
	m.taken = m.now()
	return true, nil
}
func (m *madeUp) Again() error { return nil }
func (m *madeUp) Size() image.Point {
	if m.size != (image.Point{}) {
		return m.size
	}
	return image.Pt(40, 30)
}
func (m *madeUp) Read(part image.Rectangle, out []uint32, stride int) {
	if !part.In(image.Rect(0, 0, 40, 30)) || part.Empty() {
		m.t.Errorf("%v is read, which is not on the screen", part)
	}
	for y := range part.Dy() {
		for x := range part.Dx() {
			out[y*stride+x] = m.taken.colour
		}
	}
}
func (m *madeUp) show(line string) { m.said = append(m.said, line) }
func (m *madeUp) isSeen() bool     { return !m.now().unseen }

// record runs a recording over the steps, which ends after the last of them, and returns its pictures, what
// ended it and how the bar told of it.
func (m *madeUp) record(what subject) ([]*image.Paletted, string, error) {
	var out bytes.Buffer
	what.screen, what.size = "ONE", image.Pt(40, 30)
	if what.part.Empty() {
		what.part = image.Rect(10, 10, 20, 20)
	}
	r := &recorder{subject: what, screen: m, ask: m.ask, bar: m, film: film.New(&out, what.part.Size()),
		isStopped: func() bool { return m.asked > len(m.steps) }}
	why, err := r.run()
	if err != nil {
		return nil, why, err
	}
	r.film.Close(r.length)
	if out.Len() == 0 {
		return nil, why, nil
	}
	all, err := gif.DecodeAll(&out)
	if err != nil {
		m.t.Fatal(err)
	}
	return all.Image, why, nil
}

// colours returns the colour at a place in each picture.
func colours(pictures []*image.Paletted, x, y int) []uint32 {
	var found []uint32
	for _, one := range pictures {
		if image.Pt(x, y).In(one.Rect) {
			red, green, blue, seen := one.At(x, y).RGBA()
			if seen != 0 {
				found = append(found, red>>8<<16|green>>8<<8|blue>>8)
			}
		}
	}
	return found
}

func TestNothingOfWhatIsHidden(t *testing.T) {
	const open, hidden = 0x204060, 0xff00ff
	fine, asking := step{colour: open}, step{colour: hidden, facts: facts{Closed: "password"}}
	for name, one := range map[string]struct {
		steps []step
		why   string
	}{
		// Two looks are made for each picture, one before it and one after it. It has the colour of the second.
		"a lock":                       {[]step{fine, fine, fine, {colour: hidden, facts: facts{Closed: "locked"}}}, "The screen was locked"},
		"a lock at the other look":     {[]step{fine, fine, fine, fine, {colour: hidden, facts: facts{Closed: "locked"}}}, "The screen was locked"},
		"the screens go off":           {[]step{fine, fine, fine, {colour: hidden, facts: facts{Closed: "dim"}}}, "The screens were going off"},
		"no answer":                    {[]step{fine, fine, fine, {colour: hidden, facts: facts{Closed: "silent"}}}, "Hyprland did not say any longer what may be recorded"},
		"a question":                   {[]step{fine, fine, asking, asking, asking, fine}, ""},
		"a question at the other look": {[]step{fine, fine, fine, asking, asking, asking, asking, fine, fine, fine}, ""},
		"a question before it":         {[]step{asking, asking, fine, fine}, ""},
		"a bar that is not seen":       {[]step{fine, fine, {colour: hidden, unseen: true}, {colour: hidden, unseen: true}, fine}, ""},
	} {
		m := &madeUp{t: t, steps: one.steps}
		pictures, why, err := m.record(subject{})
		if err != nil || why != one.why || len(pictures) == 0 {
			t.Errorf("%s: %q, %v, %d pictures", name, why, err, len(pictures))
		}
		if found := colours(pictures, 5, 5); slices.Contains(found, hidden) {
			t.Errorf("%s: it is in a picture: %x", name, found)
		}
	}
}

// In a second somebody can have locked the screen and opened it again.
func TestAnswersFarApart(t *testing.T) {
	fine := step{colour: 1}
	m := &madeUp{t: t, steps: []step{fine, fine, fine, fine}, slow: apart + 50*time.Millisecond}
	if pictures, why, err := m.record(subject{}); pictures != nil || why != "" || err != nil {
		t.Error(len(pictures), why, err)
	}
}

func TestPicturesOfAnotherShape(t *testing.T) {
	m := &madeUp{t: t, steps: []step{{}, {}, {}, {}}, size: image.Pt(30, 20)}
	if pictures, _, err := m.record(subject{}); pictures != nil || !errors.Is(err, errShape) {
		t.Error(len(pictures), err)
	}
}

func TestStandsStill(t *testing.T) {
	fine, asking := step{colour: 1}, step{facts: facts{Closed: "password"}}
	m := &madeUp{t: t, steps: []step{fine, fine, asking, asking, asking, asking, asking, asking, fine, fine}}
	var out bytes.Buffer
	r := &recorder{subject: subject{part: image.Rect(0, 0, 5, 5), size: image.Pt(40, 30)}, screen: m, ask: m.ask, bar: m,
		film: film.New(&out, image.Pt(5, 5)), isStopped: func() bool { return m.asked > len(m.steps) }}
	begun := time.Now()
	r.run()
	if lasted := time.Since(begun); r.length > lasted-500*time.Millisecond {
		t.Errorf("%v of %v count", r.length, lasted)
	}
	if !slices.Contains(m.said, "paused 0") || m.said[len(m.said)-1] != "recording 0" {
		t.Error(m.said)
	}
}

func TestEndsByItself(t *testing.T) {
	defer func(a time.Duration, b int64, c, d time.Duration) { longest, largest, unseen, paused = a, b, c, d }(
		longest, largest, unseen, paused)
	many := func(one step) []step { return slices.Repeat([]step{one}, 1000) }
	longest = 300 * time.Millisecond
	if _, why, _ := (&madeUp{t: t, steps: many(step{})}).record(subject{}); !strings.Contains(why, "seconds, the most") {
		t.Error(why)
	}
	longest, largest = time.Minute, 40
	if _, why, _ := (&madeUp{t: t, steps: many(step{})}).record(subject{}); !strings.Contains(why, "MB, the most") {
		t.Error(why)
	}
	largest, unseen = 1<<30, 300*time.Millisecond
	pictures, why, _ := (&madeUp{t: t, steps: many(step{unseen: true})}).record(subject{})
	if why != "The menu bar did not show it any longer" || pictures != nil {
		t.Error(why, len(pictures))
	}
	unseen, paused = time.Minute, 300*time.Millisecond
	if _, why, _ := (&madeUp{t: t, steps: many(step{facts: facts{Closed: "password"}})}).record(subject{}); !strings.Contains(why, "nothing to record") {
		t.Error(why)
	}
	for problem, want := range map[error]string{wayland.ErrGone: "The screen was unplugged or switched off",
		wayland.ErrChanged: "The screen has another size now"} {
		if _, why, err := (&madeUp{t: t, steps: []step{{}, {}, {}}, fails: problem}).record(subject{}); why != want || err != nil {
			t.Error(why, err)
		}
	}
	turned := step{facts: facts{Sizes: map[string][2]int{"ONE": {30, 40}, "TWO": {40, 30}}}}
	upright := step{facts: facts{Sizes: map[string][2]int{"ONE": {40, 30}, "TWO": {30, 40}}}}
	pictures, why, _ = (&madeUp{t: t, steps: []step{upright, upright, upright, upright, turned}}).record(subject{})
	if why != "The screen has another size now" || pictures == nil {
		t.Error(why, len(pictures))
	}
	if _, _, err := (&madeUp{t: t, steps: []step{{}, {}, {}}, fails: io.ErrUnexpectedEOF}).record(subject{}); err == nil {
		t.Error("no error")
	}
}

func TestFollowsAWindow(t *testing.T) {
	// A window of 10 x 10 units at a scale of 1.25, with a line around it, which begins half outside of the screen.
	at := func(x, y, width, height float64) facts {
		return facts{Windows: []window{{ID: "0x1", Screen: "ONE", Scale: 1.25, Place: [4]float64{x, y, width, height}}}}
	}
	s := subject{screen: "ONE", size: image.Pt(40, 30), part: image.Rect(0, 4, 9, 19), window: "0x1", around: [4]int{1, 1, 1, 1},
		off: image.Pt(6, 0)}
	for _, one := range []struct {
		name        string
		facts       facts
		frame, seen image.Rectangle
		err         error
	}{
		{"where it began", at(-4, 4, 10, 10), image.Rect(0, 4, 9, 19), image.Rect(0, 4, 9, 19), nil},
		{"moved", at(4, 8, 10, 10), image.Rect(10, 9, 19, 24), image.Rect(10, 9, 18+1, 24), nil},
		{"smaller", at(4, 8, 2, 4), image.Rect(10, 9, 19, 24), image.Rect(10, 9, 19, 16).Intersect(image.Rect(4, 9, 9, 16)), nil},
		{"larger", at(4, 8, 30, 30), image.Rect(10, 9, 19, 24), image.Rect(10, 9, 19, 24), nil},
		{"over the edge", at(4, 18, 10, 10), image.Rect(10, 22, 19, 37), image.Rect(10, 22, 19, 30), nil},
		{"on another screen", facts{Windows: []window{{ID: "0x1", Screen: "TWO", Scale: 1}}}, image.Rectangle{}, image.Rectangle{}, errAway},
		{"on another workspace", facts{Elsewhere: []string{"0x1"}}, image.Rectangle{}, image.Rectangle{}, errAway},
		{"closed", facts{Windows: []window{{ID: "0x2", Screen: "ONE"}}}, image.Rectangle{}, image.Rectangle{}, errClosed},
	} {
		frame, seen, err := s.where(one.facts)
		if frame != one.frame || seen != one.seen && !(seen.Empty() && one.seen.Empty()) || !errors.Is(err, one.err) {
			t.Errorf("%s: %v %v %v", one.name, frame, seen, err)
		}
	}
}

func TestWindowInPictures(t *testing.T) {
	const its, other = 0x204060, 0xff00ff
	at := func(x float64) facts {
		return facts{Windows: []window{{ID: "0x1", Screen: "ONE", Scale: 1, Place: [4]float64{x, 10, 10, 10}}}}
	}
	small := facts{Windows: []window{{ID: "0x1", Screen: "ONE", Scale: 1, Place: [4]float64{10, 10, 4, 10}}}}
	what := subject{window: "0x1", part: image.Rect(10, 10, 20, 20)}
	fine := step{its, at(10), false}
	// While it moves there are no pictures, as it is not known where it was in them.
	pictures, _, _ := (&madeUp{t: t, steps: []step{fine, fine, {other, at(11), false}, {other, at(12), false}, {other, at(13), false},
		{its, at(13), false}, {its, at(13), false}, {its, at(13), false}}}).record(what)
	if found := colours(pictures, 5, 5); slices.Contains(found, other) {
		t.Errorf("moving: %x", found)
	}
	// What is beside a window that was made smaller is black.
	pictures, _, _ = (&madeUp{t: t, steps: []step{fine, fine, {its, small, false}, {its, small, false}, {its, small, false}, {its, small, false}}}).record(what)
	if found := colours(pictures, 8, 5); !slices.Equal(found, []uint32{its, 0}) {
		t.Errorf("smaller: %x", found)
	}
	if found := colours(pictures, 2, 5); !slices.Equal(found, []uint32{its}) {
		t.Errorf("smaller: %x", found)
	}
	// Where windows move by and by, what is told is where one is going, and it is beside that for a while.
	going := at(12)
	going.Animated = true
	for name, first := range map[string]step{"it goes there": fine, "it comes back": {other, facts{Elsewhere: []string{"0x1"}}, false},
		"it went before the first look": {other, going, false}} {
		steps := []step{first, first, first}
		there := at(13)
		there.Animated = true
		steps = append(steps, slices.Repeat([]step{{other, there, false}}, 6)...)
		steps = append(steps, slices.Repeat([]step{{its, there, false}}, 24)...)
		pictures, _, _ = (&madeUp{t: t, steps: steps}).record(what)
		if found := colours(pictures, 5, 5); !slices.Equal(found, []uint32{its}) {
			t.Errorf("%s: %x", name, found)
		}
	}
	// It has moved since it was chosen, and its part begins inside of it, as the edge of the screen cut it.
	cut := what
	cut.off = image.Pt(3, 0)
	pictures, _, _ = (&madeUp{t: t, steps: slices.Repeat([]step{{its, at(4), false}}, 5)}).record(cut)
	if at := colours(pictures, 6, 5); !slices.Equal(at, []uint32{its}) {
		t.Errorf("moved since: %x", at)
	}
	if at := colours(pictures, 7, 5); !slices.Equal(at, []uint32{0}) {
		t.Errorf("moved since, beside it: %x", at)
	}
	_, why, _ := (&madeUp{t: t, steps: []step{fine, fine, {its, facts{}, false}}}).record(what)
	if why != "The window was closed" {
		t.Error(why)
	}
}

func TestReadFacts(t *testing.T) {
	const window = `{"id": "0x5", "screen": "ONE", "scale": 1.250000, "used": true, "place": [1.00, 2, 3, 4], "around": [1, 1, 1, 1]}`
	for answer, closed := range map[string]string{
		"\n{\n \"locked\": false\n}\n\n\n\n" + `{"closed": "", "screen": "ONE", "windows": [` + window + `], "elsewhere": ["0x7"], "sizes": {"ONE": [900, 1600]}}`: "",
		`{"locked": false} {"closed": "password", "screen": "ONE", "windows": [], "elsewhere": []}`:                                                                "password",
		`{"locked": false} {"closed": "dim"}`:    "dim",
		`{"locked": false} {"closed": "new"}`:    "silent",
		`{"locked": false} {}`:                   "silent",
		`{"locked": false} error: no such field`: "silent",
		`{"locked": false}`:                      "silent",
		`{"locked": true}`:                       "locked",
		`{"locked": true} error`:                 "locked",
		`{} {"closed": ""}`:                      "silent",
		``:                                       "silent",
		`unknown request{"closed": ""}`:          "silent",
	} {
		if found := readFacts(strings.NewReader(answer)); found.Closed != closed {
			t.Errorf("%s: %q", answer, found.Closed)
		}
	}
	told := readFacts(strings.NewReader(`{"locked": false} {"closed": "", "elsewhere": ["0x7"], "sizes": {"A \"B": [900, 1600]}}`))
	if told.Sizes[`A "B`] != [2]int{900, 1600} || !slices.Equal(told.Elsewhere, []string{"0x7"}) {
		t.Errorf("%+v", told)
	}
	t.Setenv("XDG_RUNTIME_DIR", t.TempDir())
	if found := askHyprland(); found.Closed != "silent" {
		t.Error("without Hyprland:", found.Closed)
	}
}

func TestParseSubject(t *testing.T) {
	what, err := parseSubject("ONE", "40,30", "1,2,3,4", "0x55aa,1,29,1,18,31,20")
	if err != nil || what.window != "0x55aa" || what.around != [4]int{1, 29, 1, 18} || what.part != image.Rect(1, 2, 4, 6) || what.off != image.Pt(31, 20) {
		t.Error(what, err)
	}
	for _, wrong := range [][3]string{{"40", "1,2,3,4", ""}, {"40,30", "1,2,3", ""}, {"40,30", "30,2,30,4", ""},
		{"40,30", "1,2,3,4", "0x1"}, {"40,30", "1,2,3,4", ",1,2,3,4,5,6"}, {"40,30", "1,2,3,4", "0x1,1,2,3,4"}} {
		if _, err := parseSubject("ONE", wrong[0], wrong[1], wrong[2]); err == nil {
			t.Error("taken:", wrong)
		}
	}
}

// slow is a disk that takes its time.
type slow struct {
	io.Writer
	wait <-chan bool
}

func (s slow) Write(data []byte) (int, error) {
	<-s.wait
	return s.Writer.Write(data)
}

func TestSaving(t *testing.T) {
	for _, one := range []struct {
		name string
		// The seconds after which the button is pressed, and those after which the disk is ready.
		pressed, ready time.Duration
		saved          bool
	}{
		{"not broken off", 0, 0, true},
		{"the second press of a double click", 200 * time.Millisecond, 500 * time.Millisecond, true},
		{"broken off", 1200 * time.Millisecond, 1500 * time.Millisecond, false},
	} {
		folder := t.TempDir()
		file, err := whole.New(folder)
		if err != nil {
			t.Fatal(err)
		}
		wait, pressed := make(chan bool), make(chan struct{}, 1)
		r := &recorder{bar: &madeUp{t: t, steps: []step{{}}}, film: film.New(slow{file, wait}, image.Pt(1, 1))}
		// The head of the film is written with the first picture.
		go func() { wait <- true }()
		if err := r.film.Add([]uint32{1}, 0); err != nil {
			t.Fatal(err)
		}
		time.AfterFunc(one.ready, func() { close(wait) })
		if one.pressed > 0 {
			time.AfterFunc(one.pressed, func() { pressed <- struct{}{} })
		}
		path, err := r.save(file, folder, pressed)
		// The disk is ready after that, and nothing may come of it any more.
		time.Sleep(600 * time.Millisecond)
		names, _ := os.ReadDir(folder)
		if one.saved {
			facts, wrong := os.Stat(path)
			if err != nil || wrong != nil || facts.Mode() != private || len(names) != 1 || filepath.Dir(path) != folder {
				t.Error(one.name, path, err, names)
			}
		} else if !errors.Is(err, errBrokenOff) || len(names) != 0 {
			t.Error(one.name, path, err, names)
		}
	}
}
