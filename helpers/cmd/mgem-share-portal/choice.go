// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"math"
	"strconv"
	"strings"
	"time"

	"mgem/helpers/internal/portal"
	"mgem/helpers/internal/sharing"
	"mgem/helpers/internal/shown"
)

// choice is what the person has chosen to share: a screen, a part of one, or a window.
type choice struct {
	// Screen is the name of it, such as DP-1, and Part the place in it in its pixels: x, y, width and height.
	Screen string `json:"screen"`
	Part   []int  `json:"part"`
	// Window is the address that Hyprland has for it, such as 0x55db9e02ab10.
	Window string `json:"window"`
}

// whole reports whether it is a whole screen, which alone can be shared again without a question.
func (c choice) whole() bool { return c.Screen != "" && c.Part == nil && c.Window == "" }

// screen is one as hyprctl tells of it.
type screen struct {
	Name, Make, Model, Serial string
	X, Y, Width, Height       int
	Scale                     float64
	Transform                 int
	Disabled                  bool
}

// window is one as hyprctl tells of it.
type window struct {
	Address, Class, Title string
	// StableID is its own for as long as Hyprland runs. The next window to open can get the Address of a closed one.
	StableID string
	Mapped   bool
}

// most is how long a title is at most where it is shown.
const most = 200

// facts are the screens and windows that there are.
type facts struct {
	screens []screen
	windows []window
}

// look returns them as they are now.
func look() (facts, error) {
	var f facts
	if err := portal.AskHyprland(&f.screens, "-j", "monitors"); err != nil {
		return f, err
	}
	return f, portal.AskHyprland(&f.windows, "-j", "clients")
}

// refuses reports whether a window is kept out of all pictures, as those are that ask for a password. Without an
// answer it counts as one.
func refuses(address string) bool {
	var kept struct {
		On *bool `json:"no_screen_share"`
	}
	err := portal.AskHyprland(&kept, "-j", "getprop", "address:"+address, "no_screen_share")
	return err != nil || kept.On == nil || *kept.On
}

// called returns what the person knows a screen by. Two of the same model have their names with it.
func (f facts) called(s screen) string {
	name := shown.Text(s.Model, 40, 1)
	same := 0
	for _, other := range f.screens {
		if other.Model == s.Model {
			same++
		}
	}
	switch {
	case name == "":
		return s.Name
	case same > 1:
		return name + " (" + s.Name + ")"
	}
	return name
}

// resolved is a choice that can be shared now.
type resolved struct {
	// wire is what Hyprland's portal is told of it, by way of handOn.
	wire string
	// what is what the person is told.
	what string
	// screen is the one that it is on, or nil for a window.
	screen *screen
}

var errNotThere = errors.New("what was chosen is not there")

// picked is a choice with what it was called by when the person made it: the window, or the screen.
type picked struct {
	choice
	window window
	screen screen
}

// pick returns a choice of what these facts have shown.
func (f facts) pick(c choice) (picked, error) {
	p := picked{choice: c}
	for _, one := range f.windows {
		if c.Window != "" && one.Address == c.Window && one.StableID != "" {
			p.window = one
			return p, nil
		}
	}
	for _, one := range f.screens {
		if c.Window == "" && c.Screen != "" && one.Name == c.Screen {
			p.screen = one
			return p, nil
		}
	}
	return p, errNotThere
}

// resolve checks a choice against what there is now, which has to be the same window or screen still. A part is a place
// on the screen as it was, so nothing of that may be another.
func (f facts) resolve(c picked) (resolved, error) {
	if c.Window != "" {
		for _, one := range f.windows {
			if one.Address != c.Window || one.StableID != c.window.StableID || !one.Mapped {
				continue
			}
			address, err := strconv.ParseUint(strings.TrimPrefix(one.Address, "0x"), 16, 64)
			if err != nil || refuses(one.Address) {
				return resolved{}, errNotThere
			}
			title := shown.Text(one.Title, most, 1)
			if title == "" {
				title = shown.Text(one.Class, most, 1)
			}
			return resolved{wire: "window@" + strconv.FormatUint(address, 10), what: "Window: " + title}, nil
		}
		return resolved{}, errNotThere
	}
	for at, one := range f.screens {
		if one.keep() != c.screen.keep() || c.Part != nil && one != c.screen || one.Disabled {
			continue
		}
		if c.Part == nil {
			return resolved{"screen:" + one.Name, "Screen: " + f.called(one), &f.screens[at]}, nil
		}
		place, err := one.inUnits(c.Part)
		if err != nil {
			return resolved{}, err
		}
		return resolved{"region:" + one.Name + "@" + place, "Part of " + f.called(one), &f.screens[at]}, nil
	}
	return resolved{}, errNotThere
}

// smallest is how large a part is at least, in pixels.
const smallest = 16

// inUnits returns a place in the pixels of the screen in the units that Hyprland counts in, as its portal reads it. It
// covers the whole of the place, and goes no further than the screen.
func (s screen) inUnits(part []int) (string, error) {
	width, height := s.Width, s.Height
	if s.Transform%2 == 1 {
		width, height = height, width
	}
	if len(part) != 4 || s.Scale <= 0 || part[0] < 0 || part[1] < 0 || part[2] < smallest || part[3] < smallest ||
		part[2] > width-part[0] || part[3] > height-part[1] {
		return "", fmt.Errorf("the part %v is not on the screen", part)
	}
	side := func(from, long, whole int) (int, int) {
		start := math.Floor(float64(from) / s.Scale)
		end := min(math.Ceil(float64(from+long)/s.Scale), math.Floor(float64(whole)/s.Scale))
		return int(start), int(end - start)
	}
	x, w := side(part[0], part[2], width)
	y, h := side(part[1], part[3], height)
	return fmt.Sprintf("%d,%d,%d,%d", x, y, w, h), nil
}

// What the portal keeps for a program that may share a screen again without a question. It hands it back as it was
// given, with the name of who has made it and a version.
const (
	keeper  = "mgem"
	version = 1
)

// kept is that. All of it has to fit: the next screen in the same plug can be another one.
type kept struct {
	Name   string `json:"name"`
	Make   string `json:"make"`
	Model  string `json:"model"`
	Serial string `json:"serial"`
}

func (s screen) keep() string {
	text, err := json.Marshal(kept{s.Name, s.Make, s.Model, s.Serial})
	if err != nil {
		panic(err)
	}
	return string(text)
}

// again returns the screen that the portal has kept something of, or reports that it is not there.
func (f facts) again(text string) (picked, bool) {
	for _, one := range f.screens {
		if !one.Disabled && one.keep() == text {
			return picked{choice: choice{Screen: one.Name}, screen: one}, true
		}
	}
	return picked{}, false
}

// windowList is the variable in which Hyprland's portal gives the windows to what it starts to ask the person:
// for each its number, [HC>], its class, [HT>], its title, [HE>], its address and [HA>].
const windowList = "XDPH_WINDOW_SHARING_LIST"

// handOn stands in for the program that would ask the person, and prints what they have chosen already. Without that,
// as when another program has gone round this one, it prints nothing, and nothing is shared.
func handOn(windows string, out io.Writer) error {
	reply, err := sharing.Ask(2*time.Second, sharing.TakeChoice)
	if err != nil {
		return err
	}
	if reply == nil || reply.Signature != "s" || reply.Body[0] == "" {
		return errors.New("nothing was chosen")
	}
	chosen := reply.Body[0].(string)
	if address, is := strings.CutPrefix(chosen, "window@"); is {
		number := numberOf(windows, address)
		if number == "" {
			return errNotThere
		}
		chosen = "window:" + number
	}
	_, err = fmt.Fprintln(out, "[SELECTION]/"+chosen)
	return err
}

// numberOf returns the number that the list has for the window with an address.
func numberOf(windows, address string) string {
	for entry := range strings.SplitSeq(windows, "[HA>]") {
		number, rest, _ := strings.Cut(entry, "[HC>]")
		if at := strings.LastIndex(rest, "[HE>]"); at >= 0 && rest[at+len("[HE>]"):] == address {
			return number
		}
	}
	return ""
}
