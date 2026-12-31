// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"syscall"
)

// part is something whose usual settings can be put back by itself.
type part struct {
	name string
	// says is what it has, for the person who asks for it.
	says string
	// settings are those of settings.json, by the names that Settings/Look.js has. A test
	// there compares them.
	settings []string
	// files are its places, by their names in homes.places.
	files []string
}

// everything is the name of the part that has all the others.
const everything = "all"

var parts = []part{
	{"look", "theme, colours, fonts, corners, icons, wallpaper and the terminal prompt", []string{
		"theme", "dark", "deskColour", "accentColour", "font", "fontSize", "barFont", "barFontSize", "terminalFont",
		"terminalFontSize", "fixedFont", "fixedFontSize", "documentFont", "documentFontSize", "corners",
		"iconSize", "sheets", "wallpaper", "wallpaperToned", "prompt", "promptSudo", "promptRemote", "promptContainer",
		"promptGit", "promptCounts", "promptTime", "promptFolders", "promptLines", "terminalRemote",
	}, []string{"green.json", "hyprland-look.lua"}},
	{"windows", "gaps, title bars, frames, sizes, the windows in Strip, and how a window gets the keyboard", []string{
		"gap", "stripTitles", "gridTitles", "stripWindows", "stripScreens", "stripUses", "titleStyle", "tiledTitleStyle",
		"activeFrame", "frameColour", "otherFrames", "stackActive", "stackOther", "frameWidth", "clickFocus",
		"stacksStay", "browserTitle", "browserColours", "ownClose", "windowSizes",
		"sizeFramed",
	}, []string{"hyprland-look.lua"}},
	// The last two are what older settings have.
	{"depth", "how windows stand out: shadows, dimming, and the gap around them", []string{
		"depth", "shadow", "dimOthers",
	}, []string{"hyprland-look.lua"}},
	{"shortcuts", "the keys of the whole desktop, and those of your own", nil,
		[]string{"shortcuts.json", "hyprland-keys.lua"}},
	{"screens", "resolution, scale, place and which screens are on", nil,
		[]string{"screens.json", "screens-before.json", "hyprland-screens.lua"}},
	{"bar", "what the menu bar shows, and its font", []string{
		"barParts", "barHidden", "background", "firstMenu", "deskWord", "barFont",
		"barFontSize",
	}, nil},
	{"keyboard", "layouts, special keys and repeating, and the mouse and the touchpad", []string{
		"layouts", "layoutSwitch", "capsLock", "composeKey", "repeatDelay", "repeatRate", "pointerSpeed",
		"pointerAcceleration", "leftHanded", "pointers", "hidePointer", "hidePointerTyping", "mouseNatural",
		"padNatural", "padTap", "padDrag", "padDragLock", "padOffTyping", "oneClick",
	}, []string{"hyprland-look.lua"}},
	// The settings that no other part has, such as those for the power, go with the whole file.
	{everything, "all of these, the other settings of the Control Panel, and hyprland.lua, your own file for Hyprland", nil,
		[]string{
			"settings.json", "shortcuts.json", "screens.json", "hyprland.lua", "green.json", "screens-before.json",
			"hyprland-look.lua", "hyprland-keys.lua", "hyprland-screens.lua", "region",
		}},
}

// partCalled returns the part with this name.
func partCalled(name string) (part, bool) {
	at := slices.IndexFunc(parts, func(p part) bool { return p.name == name })
	if at < 0 {
		return part{}, false
	}
	return parts[at], true
}

// homes are the folders of the person.
type homes struct {
	home, config, state, data string
	// processes is where the kernel tells of them: /proc.
	processes string
}

// findHomes reads them from the environment. They have to belong to whoever asks: with
// another's, such as after sudo, files would change their owner.
func findHomes() (homes, error) {
	home := os.Getenv("HOME")
	facts, err := os.Stat(home)
	if err != nil || !filepath.IsAbs(home) {
		return homes{}, errors.New("there is no home folder")
	}
	if owner, known := facts.Sys().(*syscall.Stat_t); !known || int(owner.Uid) != os.Getuid() {
		return homes{}, fmt.Errorf("%s belongs to someone else; run this as that person", home)
	}
	h := homes{home: home, processes: "/proc"}
	for _, folder := range []struct {
		to              *string
		variable, usual string
	}{{&h.config, "XDG_CONFIG_HOME", ".config"}, {&h.state, "XDG_STATE_HOME", ".local/state"}, {&h.data, "XDG_DATA_HOME", ".local/share"}} {
		*folder.to = os.Getenv(folder.variable)
		if *folder.to == "" {
			*folder.to = filepath.Join(home, folder.usual)
		}
		if !filepath.IsAbs(*folder.to) {
			return homes{}, fmt.Errorf("%s has no whole path", folder.variable)
		}
		*folder.to = filepath.Join(*folder.to, "mgem")
	}
	return h, nil
}

// place is a file or a folder that can be put aside.
type place struct {
	path string
	// made says that mgem-shell makes it from the others, and keeps it in step while it runs.
	made bool
}

// configFolder is the name of the place that is the folder with the settings itself.
const configFolder = "mgem"

// places returns all that this program ever moves, by the names that they have when put aside.
func (h homes) places() map[string]place {
	return map[string]place{
		configFolder:           {path: h.config},
		"settings.json":        {path: filepath.Join(h.config, "settings.json")},
		"shortcuts.json":       {path: filepath.Join(h.config, "shortcuts.json")},
		"screens.json":         {path: filepath.Join(h.config, "screens.json")},
		"hyprland.lua":         {path: filepath.Join(h.config, "hyprland.lua")},
		"green.json":           {path: filepath.Join(h.data, "themes", "green.json")},
		"screens-before.json":  {path: filepath.Join(h.state, "screens-before.json")},
		"hyprland-look.lua":    {path: filepath.Join(h.state, "hyprland-look.lua"), made: true},
		"hyprland-keys.lua":    {path: filepath.Join(h.state, "hyprland-keys.lua"), made: true},
		"hyprland-screens.lua": {path: filepath.Join(h.state, "hyprland-screens.lua"), made: true},
		"region":               {path: filepath.Join(h.state, "region"), made: true},
	}
}

// inConfig says whether a place is in the folder with the settings.
func (h homes) inConfig(p place) bool { return filepath.Dir(p.path) == h.config }

// shown returns a path as people write it.
func (h homes) shown(path string) string {
	if rest, within := strings.CutPrefix(path, h.home+"/"); within {
		return "~/" + rest
	}
	return path
}

// shellRuns says whether this person has a mgem-shell. It makes its files anew when the
// settings change, and would not when only they had gone.
func (h homes) shellRuns() bool {
	names, _ := filepath.Glob(filepath.Join(h.processes, "[0-9]*", "comm"))
	return slices.ContainsFunc(names, func(name string) bool {
		facts, err := os.Stat(name)
		if err != nil {
			return false
		}
		owner, known := facts.Sys().(*syscall.Stat_t)
		text, _ := os.ReadFile(name)
		// One with the usual settings for one session makes nothing from the person's own: see bin/mgem-session.
		variables, _ := os.ReadFile(filepath.Join(filepath.Dir(name), "environ"))
		return known && int(owner.Uid) == os.Getuid() && string(text) == "mgem-shell\n" &&
			!strings.Contains("\x00"+string(variables), "\x00MGEM_USUAL=")
	})
}

// change is what becomes of one place.
type change struct {
	name string
	// says tells the person.
	says string
	// had says whether something is there now.
	had bool
	// text is what comes there, or nil for nothing.
	text []byte
	// from is a file or link that comes there in place of a text, or empty.
	from string
}

func (c change) comes() bool { return c.text != nil || c.from != "" }

func there(path string) bool {
	_, err := os.Lstat(path)
	return err == nil
}

// changesFor returns what has to change for these parts to have their usual settings. Places that
// have nothing of the person's are left out.
func (h homes) changesFor(chosen []part) ([]change, error) {
	whole := slices.ContainsFunc(chosen, func(p part) bool { return p.name == everything })
	var names, settings []string
	for _, p := range chosen {
		names = append(names, p.files...)
		settings = append(settings, p.settings...)
	}
	places, running := h.places(), h.shellRuns()
	// A folder that is a link belongs to something else, such as a store of one's own for settings.
	facts, err := os.Lstat(h.config)
	linked := err == nil && !facts.IsDir()

	var found []change
	if linked && whole {
		found = append(found, change{name: configFolder, had: true, says: "the link is moved away, and what it leads to stays as it is"})
	}
	if len(settings) > 0 && !whole {
		if c, some := h.withoutSettings(settings); some {
			found = append(found, c)
		}
	}
	slices.Sort(names)
	for _, name := range slices.Compact(names) {
		p := places[name]
		if !there(p.path) || p.made && running || linked && whole && h.inConfig(p) {
			continue
		}
		says := "is moved away"
		if p.made {
			says = "is moved away, and made again at the next login"
		} else if name == "green.json" {
			says = "is moved away: this theme of your own stands in for the usual one"
		}
		found = append(found, change{name: name, had: true, says: says})
	}
	return found, h.behindLink(found)
}

// behindLink returns an error when one of the changes is to a file in a folder with settings that
// is itself a link.
func (h homes) behindLink(changes []change) error {
	facts, err := os.Lstat(h.config)
	if err != nil || facts.IsDir() || !slices.ContainsFunc(changes, func(c change) bool { return h.inConfig(h.places()[c.name]) }) ||
		slices.ContainsFunc(changes, func(c change) bool { return c.name == configFolder }) {
		return nil
	}
	return fmt.Errorf("%s is a link, and the files behind it are not touched. \"mgem reset all\" moves the link away",
		h.shown(h.config))
}

// withoutSettings returns settings.json without these settings, and whether that is a change at all.
func (h homes) withoutSettings(names []string) (change, bool) {
	c, path := change{name: "settings.json", had: true}, h.places()["settings.json"].path
	if !there(path) {
		return c, false
	}
	text, gone, err := without(path, names)
	if err != nil {
		c.says = "has a mistake in it and cannot be read, so all of it is moved away, with the settings of other parts"
		return c, true
	}
	c.text = text
	c.says = fmt.Sprintf("goes back to the usual for %d of its settings; the others stay", gone)
	return c, gone > 0
}
