// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"net/url"
	"path/filepath"
	"regexp"
	"slices"
	"strings"
	"time"

	"mgem/helpers/internal/dbus"
	"mgem/helpers/internal/shown"
)

// What is kept of a notice, in letters and lines.
const (
	maxName, maxTitle, maxText = 40, 200, 2000
	maxLines                   = 30
	maxActions, maxAction      = 4, 40
	// Bytes in what a program calls an action, which is only handed back to it.
	maxKey  = 200
	maxApp  = 100
	maxPath = 4000
)

// For how many seconds a notice is on the screen: usually, and at least and at most when the
// program has a wish.
const usualWait, minWait, maxWait = 7, 3, 30

// defaultKey is the action that a click on the notice stands for.
const defaultKey = "default"

// iconName is the name of an icon in the icon theme. It is no path.
var iconName = regexp.MustCompile(`^[A-Za-z0-9][A-Za-z0-9._+@ -]{0,199}$`)

// action is something that the program offers to do.
type action struct {
	Key  string `json:"key"`
	Text string `json:"text"`
}

// notice is one notice as it is kept, and as the shell and the window are told of it.
type notice struct {
	ID uint32 `json:"id"`
	// Rev grows when the program puts something else in its place. What the person asks for
	// says which one was seen.
	Rev  uint32 `json:"rev"`
	Time int64  `json:"time"` // in milliseconds since 1970
	// App is the id of the Flatpak app that sent it, or empty for a program outside a sandbox.
	App string `json:"app"`
	// Name is what the program calls itself. Any program can call itself anything.
	Name     string   `json:"name"`
	Title    string   `json:"title"`
	Text     string   `json:"text"`
	Critical bool     `json:"critical"`
	Resident bool     `json:"resident"`
	Unread   bool     `json:"unread"`
	Wait     int      `json:"wait"` // in seconds, 0 for one that stays on the screen
	Icon     string   `json:"icon"` // its name in the icon theme, or empty
	Picture  string   `json:"picture"`
	Themed   bool     `json:"themed"` // whether the picture is only that of Icon
	Actions  []action `json:"actions"`
	// Open is whether nobody has closed it yet in this session, also when the program has gone.
	Open bool `json:"open"`
	// Sender is the program on the bus as long as it is there and has not been told that the
	// notice is closed. Without one there are no Actions.
	Sender string `json:"sender,omitempty"`

	// passing is one that the program does not want to be kept.
	passing bool
}

// program returns what a person's choice for the program is kept under.
func (n *notice) program() string {
	if n.App != "" {
		return n.App
	}
	return n.Name
}

// size is about how many bytes the notice takes up in the file.
func (n *notice) size() int {
	size := 400 + len(n.Title) + len(n.Text)
	for _, one := range n.Actions {
		size += len(one.Key) + len(one.Text)
	}
	return size
}

// drawing is where the picture of a notice can come from: the points themselves, or files and
// names for the icon theme, the best first.
type drawing struct {
	points  *points
	sources []string
}

// points is a picture that was sent as such, with its size checked against its data.
type points struct {
	width, height, stride, channels int
	data                            []byte
}

// notifySignature has the types of what Notify takes: the name of the program, the number of the
// notice to replace, an icon, title, text, actions, hints, and the time on the screen.
const notifySignature = "susssasa{sv}i"

// read returns the notice in a call of Notify, whose Signature has been checked, and where its
// picture can come from.
func read(call *dbus.Message, from identity, now time.Time) (*notice, drawing) {
	icon, title, text := call.Body[2].(string), call.Body[3].(string), call.Body[4].(string)
	hints := call.Body[6].(dbus.Dict)
	entry, _ := hints["desktop-entry"].(string)
	n := &notice{
		Time: now.UnixMilli(), App: from.app, Sender: call.Sender, Unread: true, Open: true,
		Name: shown.Text(call.Body[0].(string), maxName, 1), Title: shown.Text(title, maxTitle, 1),
		Text:     shown.Text(text, maxText, maxLines),
		Critical: number(hints["urgency"]) == 2, Resident: number(hints["resident"]) == 1,
		Actions: actions(call.Body[5].([]string)), passing: number(hints["transient"]) == 1,
	}
	// The desktop portal gives no name, and has the id of the app here. A choice for that app is kept under
	// the same id, so it has to be whole.
	for _, name := range []string{shown.Text(entry, maxApp, 1), from.file} {
		if n.Name == "" {
			n.Name = name
		}
	}
	if !n.Critical {
		n.Wait = wait(call.Body[7].(int32))
	}

	var look drawing
	for _, name := range []string{"image-data", "image_data", "icon_data"} {
		if look.points == nil {
			look.points = pointsIn(hints[name])
		}
	}
	path, _ := hints["image-path"].(string)
	if path == "" {
		path, _ = hints["image_path"].(string)
	}
	for _, name := range []string{path, icon, entry, from.app} {
		if name = source(name); name == "" || slices.Contains(look.sources, name) {
			continue
		}
		look.sources = append(look.sources, name)
		if n.Icon == "" && name[0] != '/' {
			n.Icon = name
		}
	}
	return n, look
}

// number returns what a hint says that is a number or a truth, as programs use several types.
func number(hint any) int {
	switch v := hint.(type) {
	case bool:
		if v {
			return 1
		}
	case byte:
		return int(v)
	case int32:
		return int(v)
	case uint32:
		return int(v)
	}
	return 0
}

// wait returns for how many seconds a notice is on the screen, from the milliseconds that a
// program asks for. Below 0 leaves it to us, and 0 asks for ever.
func wait(asked int32) int {
	switch {
	case asked < 0:
		return usualWait
	case asked == 0:
		return maxWait
	}
	return min(max(int(asked/1000), minWait), maxWait)
}

// actions returns the first of the actions in a list of keys, each with a text after it.
func actions(given []string) []action {
	var found []action
	for i := 0; i+1 < len(given) && len(found) < maxActions; i += 2 {
		one := action{Key: given[i], Text: shown.Text(given[i+1], maxAction, 1)}
		if len(one.Key) <= maxKey && (one.Text != "" || one.Key == defaultKey) {
			found = append(found, one)
		}
	}
	return found
}

// source returns the whole path or the name in the icon theme that a program gives for a
// picture, or an empty text for anything else, such as an address on the network.
func source(given string) string {
	if strings.HasPrefix(given, "file:") {
		address, err := url.Parse(given)
		if err != nil || address.Host != "" && address.Host != "localhost" {
			return ""
		}
		given = address.Path
	}
	if len(given) <= maxPath && filepath.IsAbs(given) && !strings.Contains(given, "\x00") {
		return filepath.Clean(given)
	}
	if iconName.MatchString(given) {
		return given
	}
	return ""
}

// pointsIn returns the picture in a hint, or nil when there is none or it is not as large as it
// says.
func pointsIn(hint any) *points {
	parts, _ := hint.([]any)
	if len(parts) != 7 {
		return nil
	}
	width, height, stride, channels := number(parts[0]), number(parts[1]), number(parts[2]), number(parts[5])
	data, isBytes := parts[6].([]byte)
	alpha, isTruth := parts[3].(bool)
	switch {
	case !isBytes, !isTruth, number(parts[4]) != 8,
		channels != 3 && channels != 4, alpha != (channels == 4),
		width < 1, height < 1, width > maxSide, height > maxSide,
		stride < width*channels, stride > len(data),
		// The last row need not be filled up.
		(height-1)*stride+width*channels > len(data):
		return nil
	}
	return &points{width: width, height: height, stride: stride, channels: channels, data: data}
}
