// SPDX-License-Identifier: GPL-3.0-or-later

// What a recording asks Hyprland, and what it makes of the answer.

package main

import (
	"encoding/json"
	"errors"
	"fmt"
	"image"
	"io"
	"math"
	"net"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"time"
)

// facts is what pictures.seen in hyprland/pictures.lua tells, and whether the session is locked.
type facts struct {
	// Closed says why there may be no picture now: "locked", "password", "dim", or "silent" when Hyprland
	// does not say. It is empty when there may be one.
	Closed    string
	Windows   []window
	Elsewhere []string
	// Sizes has the width and height of each screen in pixels, as one sees it.
	Sizes map[string][2]int
}

// window is one that can be seen: where it is on its screen, in units, and how many pixels a unit has.
type window struct {
	ID, Screen string
	Scale      float64
	Place      [4]float64
}

// question asks for both at once, as hyprctl would.
const question = "[[BATCH]]j/locked;/repl return mgem.pictures.seen()"

// longestAnswer is more than Hyprland says of hundreds of windows.
const longestAnswer = 1 << 20

// askHyprland returns the facts as they are now.
func askHyprland() facts {
	path := filepath.Join(os.Getenv("XDG_RUNTIME_DIR"), "hypr", os.Getenv("HYPRLAND_INSTANCE_SIGNATURE"), ".socket.sock")
	conn, err := net.DialTimeout("unix", path, time.Second)
	if err != nil {
		return facts{Closed: "silent"}
	}
	defer conn.Close()
	conn.SetDeadline(time.Now().Add(3 * time.Second))
	if _, err := io.WriteString(conn, question); err != nil {
		return facts{Closed: "silent"}
	}
	return readFacts(io.LimitReader(conn, longestAnswer))
}

// readFacts reads the answer: two objects of JSON, one after the other.
func readFacts(answer io.Reader) facts {
	var lock struct{ Locked *bool }
	var seen struct {
		Closed *string
		facts
	}
	in := json.NewDecoder(answer)
	if in.Decode(&lock) != nil || lock.Locked == nil {
		return facts{Closed: "silent"}
	}
	if *lock.Locked {
		return facts{Closed: "locked"}
	}
	if in.Decode(&seen) != nil || seen.Closed == nil || !slices.Contains([]string{"", "password", "dim"}, *seen.Closed) {
		return facts{Closed: "silent"}
	}
	seen.facts.Closed = *seen.Closed
	return seen.facts
}

// subject is what is recorded: always the same part of a screen, or a window wherever it is on it.
type subject struct {
	screen string
	// size is that of the whole screen, and part what was chosen on it, in pixels.
	size image.Point
	part image.Rectangle
	// window is the id of the window, or empty, and around how many pixels the part had outside of it
	// at the left, above, at the right and below.
	window string
	around [4]int
	// off is where the part began on the window with what is around it, which can hang over the edge of
	// the screen. It is known once the window was found.
	off   image.Point
	found bool
}

var (
	errClosed = errors.New("The window was closed")
	errAway   = errors.New("the window cannot be seen")
)

// parseSubject reads the size of a screen, a part of it, and "id,left,above,right,below" for a window or an
// empty text for none.
func parseSubject(screen, size, part, window string) (subject, error) {
	s := subject{screen: screen}
	whole, err := parsePart("0,0," + size)
	if err != nil {
		return s, err
	}
	s.size = whole.Size()
	if s.part, err = parsePart(part); err != nil {
		return s, err
	}
	if !s.part.In(whole) {
		return s, fmt.Errorf("%v is not all in %v", s.part, s.size)
	}
	if window != "" {
		id, around, _ := strings.Cut(window, ",")
		a := &s.around
		if n, _ := fmt.Sscanf(around, "%d,%d,%d,%d", &a[0], &a[1], &a[2], &a[3]); id == "" || n != 4 {
			return s, fmt.Errorf("%q is no window", window)
		}
		s.window = id
	}
	return s, nil
}

// where returns the part of the screen that the picture shows now, and how much of that may be seen: of
// a window nothing that is beside it. It is errAway while the window is on another workspace or screen.
func (s *subject) where(now facts) (frame, seen image.Rectangle, err error) {
	if s.window == "" {
		return s.part, s.part, nil
	}
	at := slices.IndexFunc(now.Windows, func(one window) bool { return one.ID == s.window })
	if at < 0 {
		if slices.Contains(now.Elsewhere, s.window) {
			return frame, seen, errAway
		}
		return frame, seen, errClosed
	}
	one := now.Windows[at]
	if one.Screen != s.screen {
		return frame, seen, errAway
	}
	pixels := func(units float64) int { return int(math.Floor(units*one.Scale + 0.5)) }
	x, y, width, height := one.Place[0], one.Place[1], one.Place[2], one.Place[3]
	box := image.Rect(pixels(x)-s.around[0], pixels(y)-s.around[1],
		pixels(x+width)+s.around[2], pixels(y+height)+s.around[3])
	if !s.found {
		s.off, s.found = s.part.Min.Sub(box.Min), true
	}
	corner := box.Min.Add(s.off)
	frame = image.Rectangle{Min: corner, Max: corner.Add(s.part.Size())}
	return frame, frame.Intersect(box).Intersect(image.Rectangle{Max: s.size}), nil
}
