// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"errors"
	"fmt"
	"image"
	"os"
	"path/filepath"
	"time"

	"mgem/helpers/internal/film"
	"mgem/helpers/internal/wayland"
	"mgem/helpers/internal/whole"
)

const (
	// between is how long it is from one picture of a recording to the next, at least.
	between = 100 * time.Millisecond
	// quiet is how long a change is waited for before it is looked again at what may be seen.
	quiet = 400 * time.Millisecond
	// apart is how far two answers of Hyprland can lie apart. In less than that nobody locks the screen and
	// opens it again.
	apart = time.Second
	// settles is for how long a window has to be at one place, where windows move there by and by: Hyprland says
	// at once where it is going, and not where it is.
	settles = time.Second
)

// Where a recording ends by itself. A test shortens these.
var (
	// longest and largest are how long it can be, and about how many bytes.
	longest       = 60 * time.Second
	largest int64 = 50_000_000
	// unseen is how long the bar may show nothing: mgem-shell is started again in less.
	unseen = 10 * time.Second
	// paused is how long it can stand still.
	paused = 5 * time.Minute
)

// screen gives the pictures, as wayland.Screen does.
type screen interface {
	Next(until time.Time) (bool, error)
	Again() error
	Size() image.Point
	Read(part image.Rectangle, out []uint32, stride int)
}

// bar shows that something is recorded, as sign does.
type bar interface {
	show(line string)
	isSeen() bool
}

// recorder makes one recording.
type recorder struct {
	subject subject
	screen  screen
	ask     func() facts
	bar     bar
	film    *film.Film
	// isStopped returns whether the person wants it to end.
	isStopped func() bool

	// last is the newest view, and again whether the next picture has to be a new one, as what is on the
	// screen may have been something else when the one that was asked for was taken.
	last  view
	again bool
	// moved is when the window was last seen to have another place.
	moved time.Time
	// length is how long it is, without the time in which it stood still, and still since when that is.
	length time.Duration
	still  time.Time
	pixels []uint32
}

// view is what may be recorded at one moment.
type view struct {
	at time.Time
	// open is whether anything may be.
	open bool
	// frame is what the picture shows of the screen, and seen how much of that is not left black.
	frame, seen image.Rectangle
}

// run records until something ends that, and returns what, as a sentence without its end. It is empty when it was the
// person. An error says that nothing came of it.
func (r *recorder) run() (string, error) {
	r.pixels = make([]uint32, r.subject.part.Dx()*r.subject.part.Dy())
	r.still = time.Now()
	r.again = true
	// It was there when it was chosen.
	r.last = view{frame: r.subject.part, seen: r.subject.part}
	for next := time.Now(); ; next = later(next.Add(between), time.Now()) {
		time.Sleep(time.Until(next))
		if why, ended := r.look(); ended {
			return why, nil
		}
		if !r.last.open {
			continue
		}
		if r.again {
			if err := r.screen.Again(); err != nil {
				return "", err
			}
			r.again = false
		}
		changed, err := r.screen.Next(time.Now().Add(quiet))
		if errors.Is(err, wayland.ErrGone) {
			return "The screen was unplugged or switched off", nil
		}
		if errors.Is(err, wayland.ErrChanged) {
			return otherSize, nil
		}
		if changed && r.screen.Size() != r.subject.size {
			// The size that Hyprland tells is the right one, or look would have ended it.
			return "", errShape
		}
		if err != nil {
			return "", err
		}
		// Only now is it known whether there may be a picture of what was on the screen.
		if why, ended := r.look(); ended {
			return why, nil
		}
		if !changed || r.again {
			continue
		}
		if err := r.take(); err != nil {
			return "", err
		}
		if r.film.Size() >= largest {
			return fmt.Sprintf("It has reached %d MB, the most that one can have", largest/1_000_000), nil
		}
	}
}

// otherSize is what ends a recording when the screen is turned or gets another mode.
const otherSize = "The screen has another size now"

// errShape is for a fault of Hyprland: when a screen is turned and nothing else changes, its frames can keep the
// shape that they had, with a part cut off, until it gets another scale.
var errShape = errors.New("Hyprland gives no whole pictures of a screen that was just turned. " +
	"Another scale and back again mends that")

func later(one, other time.Time) time.Time {
	if one.After(other) {
		return one
	}
	return other
}

// look finds out what may be recorded now, tells the bar, and returns whether the recording is over, and why.
func (r *recorder) look() (string, bool) {
	found := r.ask()
	now := view{at: time.Now()}
	switch found.Closed {
	case "locked":
		return "The screen was locked", true
	case "dim":
		return "The screens were going off", true
	case "silent":
		return "Hyprland did not say any longer what may be recorded", true
	}
	if size, known := found.Sizes[r.subject.screen]; known && size != [2]int{r.subject.size.X, r.subject.size.Y} {
		// The frames do not always tell, for the reason that errShape has.
		return otherSize, true
	}
	var err error
	now.frame, now.seen, err = r.subject.where(found)
	if errors.Is(err, errClosed) {
		return err.Error(), true
	}
	seen := r.bar.isSeen()
	now.open = found.Closed == "" && err == nil && seen
	if now.open && r.last.open {
		r.length += now.at.Sub(r.last.at)
	}
	if now.open {
		r.still = now.at
	}
	if now.frame != r.last.frame || now.seen != r.last.seen {
		r.moved, r.again = now.at, true
	}
	if !now.open || !r.last.open || now.at.Sub(r.last.at) > apart || found.Animated && now.at.Sub(r.moved) < settles {
		r.again = true
	}
	r.last = now
	switch {
	case r.isStopped():
		return "", true
	case r.length >= longest:
		return fmt.Sprintf("It has reached %d seconds, the most that one can have", int(longest.Seconds())), true
	case !seen && now.at.Sub(r.still) > unseen:
		return "The menu bar did not show it any longer", true
	case now.at.Sub(r.still) > paused:
		return fmt.Sprintf("There was nothing to record for %d minutes", int(paused.Minutes())), true
	}
	word := "recording"
	if !now.open && seen {
		word = "paused"
	}
	r.bar.show(fmt.Sprintf("%s %d", word, int(r.length.Seconds())))
	return "", false
}

// take puts the newest picture into the film.
func (r *recorder) take() error {
	frame, seen := r.last.frame, r.last.seen
	if seen != frame {
		clear(r.pixels)
	}
	if !seen.Empty() {
		from := seen.Min.Sub(frame.Min)
		r.screen.Read(seen, r.pixels[from.Y*frame.Dx()+from.X:], frame.Dx())
	}
	return r.film.Add(r.pixels, r.length)
}

// errBrokenOff says that the person did not want the recording any longer.
var errBrokenOff = errors.New("It was broken off")

// certain is for how long a press of the button does nothing after the recording has ended: it may be
// the second one of a double click.
const certain = time.Second

// save ends the film and gives its file, which it closes, a name in the folder. That can take long on a slow
// disk, and is broken off when the button is pressed.
func (r *recorder) save(file *whole.File, folder string, pressed <-chan struct{}) (string, error) {
	type result struct {
		path string
		err  error
	}
	begun := time.Now()
	line := fmt.Sprintf("saving %d", int(r.length.Seconds()))
	done := make(chan result, 1)
	go func() {
		defer file.Close()
		err := r.film.Close(r.length)
		path := ""
		if err == nil {
			path, err = file.Name(names(folder, named("recording", begun), ".gif"), private)
		}
		done <- result{path, err}
	}()
	r.bar.show(line)
	again := time.NewTicker(answersIn / 3)
	defer again.Stop()
	for {
		select {
		case got := <-done:
			if got.err != nil {
				return "", reason(folder, got.err)
			}
			return got.path, nil
		case <-pressed:
			if time.Since(begun) > certain && file.Drop() {
				return "", errBrokenOff
			}
		case <-again.C:
			r.bar.show(line)
		}
	}
}

// record makes a recording of a part of the screen with this name, or of a window, and saves it in the folder.
func record(what subject, folder string, pointer bool) outcome {
	failed := func(err error) outcome { return outcome{recorded: true, unsaved: err, uncopied: err} }
	if err := makeFolder(folder); err != nil {
		return failed(err)
	}
	// Until it is whole the file has no name, so that nothing is left of it when this program is killed.
	file, err := whole.New(folder)
	if err != nil {
		return failed(reason(folder, err))
	}
	source, err := wayland.Open(what.screen, pointer)
	if err != nil {
		return failed(err)
	}
	defer source.Close()
	bar := newSign()
	defer bar.close()
	stop := filepath.Join(os.Getenv("XDG_RUNTIME_DIR"), "mgem-recording.stop")
	os.Remove(stop)
	defer os.Remove(stop)
	r := &recorder{subject: what, screen: source, ask: askHyprland, bar: bar,
		film: film.New(file, what.part.Size()), isStopped: func() bool {
			select {
			case <-bar.pressed:
				return true
			default:
				_, err := os.Lstat(stop)
				return err == nil
			}
		}}
	why, err := r.run()
	if err != nil {
		return failed(reason(folder, err))
	}
	if r.film.Size() == 0 {
		if why == "" {
			why = errBrokenOff.Error()
		}
		return failed(errors.New(why))
	}
	path, err := r.save(file, folder, bar.pressed)
	if err != nil {
		return failed(err)
	}
	return outcome{recorded: true, path: path, ended: why, uncopied: copyFile(path)}
}
