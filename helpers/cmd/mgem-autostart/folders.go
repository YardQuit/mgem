// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"cmp"
	"errors"
	"fmt"
	"io/fs"
	"os"
	"path/filepath"
	"slices"
	"strings"

	"mgem/helpers/internal/shown"
	"mgem/helpers/internal/whole"
)

// How much of a name and of a command is shown.
const (
	longestName    = 100
	longestCommand = 500
)

// linked begins the line in which a file that took the place of a link says where that led.
const linked = "# mgem-link: "

// folders are where the files are looked for.
type folders struct {
	// autostart has the folders with what starts, the person's own first.
	autostart []string
	// applications has the folders with what is installed.
	applications []string
	// desktops has the names of the desktop in use.
	desktops []string
}

func fromEnvironment() folders {
	home, _ := os.UserHomeDir()
	// The folders of a list, each with sub added. A relative one does not count.
	list := func(own, ownUsual, all, allUsual, sub string) []string {
		first := os.Getenv(own)
		if !filepath.IsAbs(first) {
			first = filepath.Join(home, ownUsual)
		}
		found := []string{filepath.Join(first, sub)}
		for _, folder := range filepath.SplitList(cmp.Or(os.Getenv(all), allUsual)) {
			if filepath.IsAbs(folder) {
				found = append(found, filepath.Join(folder, sub))
			}
		}
		return found
	}
	return folders{
		autostart:    list("XDG_CONFIG_HOME", ".config", "XDG_CONFIG_DIRS", "/etc/xdg", "autostart"),
		applications: list("XDG_DATA_HOME", ".local/share", "XDG_DATA_DIRS", "/usr/local/share:/usr/share", "applications"),
		desktops:     strings.Split(os.Getenv("XDG_CURRENT_DESKTOP"), ":"),
	}
}

// found is one program of the autostart folders: the file that counts, and the one of the
// computer that it stands before, if there is one.
type found struct {
	name  string
	own   bool
	file  entry
	below *entry
}

// all returns what is in the folders by the name without .desktop, which is how systemd tells
// one from another: the first folder that has a name decides.
func (f folders) all() map[string]*found {
	all := map[string]*found{}
	for place, folder := range f.autostart {
		entries, _ := os.ReadDir(folder)
		for _, one := range entries {
			name := one.Name()
			stem := strings.TrimSuffix(name, ".desktop")
			// What a write of ours has left, or is busy with.
			if strings.HasPrefix(name, ".") && strings.HasSuffix(name, ".part") {
				continue
			}
			already := all[stem]
			if already != nil && (place == 0 || already.below != nil || !already.own) {
				continue
			}
			file, err := read(filepath.Join(folder, name))
			if err != nil {
				continue
			}
			if already != nil {
				already.below = &file
			} else {
				all[stem] = &found{name: name, own: place == 0, file: file}
			}
		}
	}
	return all
}

// told returns what a program is told of by: its own file, or the computer's where its own
// only switches it off.
func (one *found) told() entry {
	if one.below != nil && one.file.hidden() && one.file.keys["Exec"] == "" {
		return *one.below
	}
	return one.file
}

// listed reports whether a program starts, or would if the person had not switched it off.
func (f folders) listed(one *found) bool {
	// What the computer keeps off is none of the person's to switch on.
	return one != nil && (one.own || !one.file.hidden()) && one.told().starts(f.desktops)
}

// shownProgram is what the Control Panel shows of one.
type shownProgram struct {
	Name    string `json:"name"`
	Title   string `json:"title"`
	Command string `json:"command"`
	Icon    string `json:"icon"`
	On      bool   `json:"on"`
}

func (f folders) list() []shownProgram {
	list := []shownProgram{}
	for stem, one := range f.all() {
		if !f.listed(one) {
			continue
		}
		told := one.told()
		list = append(list, shownProgram{
			Name:    one.name,
			Title:   cmp.Or(shown.Text(told.value("Name"), longestName, 1), shown.Text(stem, longestName, 1)),
			Command: shown.Text(told.value("Exec"), longestCommand, 1),
			Icon:    shown.Text(told.value("Icon"), longestCommand, 1),
			On:      !one.file.hidden(),
		})
	}
	slices.SortFunc(list, func(a, b shownProgram) int {
		return cmp.Or(strings.Compare(strings.ToLower(a.Title), strings.ToLower(b.Title)), strings.Compare(a.Name, b.Name))
	})
	return list
}

// named returns the program of this file name, which must be listed.
func (f folders) named(name string) (*found, error) {
	one := f.all()[strings.TrimSuffix(name, ".desktop")]
	if !f.listed(one) || one.name != name {
		return nil, fmt.Errorf("%s is not among what starts at login.", shown.Text(name, longestName, 1))
	}
	return one, nil
}

// write puts a file in the person's own folder.
func (f folders) write(name, text string) error {
	if err := os.MkdirAll(f.autostart[0], 0o700); err != nil {
		return err
	}
	path := filepath.Join(f.autostart[0], name)
	mode := fs.FileMode(0o644)
	if info, err := os.Stat(path); err == nil {
		mode = info.Mode().Perm()
	}
	return whole.Write(path, []byte(text), mode)
}

// off keeps a program from starting, by Hidden=true in a file of the person's own.
func (f folders) off(name string) error {
	one, err := f.named(name)
	if err != nil || one.file.hidden() {
		return err
	}
	path := filepath.Join(f.autostart[0], one.name)
	if !one.own {
		if exists(path) {
			return fmt.Errorf("%s cannot be read, so it is left as it is.", path)
		}
		// Only what says that it is off. The computer's file goes on to be the one that tells the rest.
		return f.write(one.name, "# Written by MGEM to keep this program from starting at login.\n"+group+
			"\nType=Application\nName="+one.file.keys["Name"]+"\nHidden=true\n")
	}
	text, err := one.file.switchedOff()
	if err != nil {
		return err
	}
	// A link is not written through: what it leads to may be a file of another program.
	if target, err := os.Readlink(path); err == nil {
		text = linked + target + "\n" + text
	}
	return f.write(one.name, text)
}

// on takes back what keeps a program from starting.
func (f folders) on(name string) error {
	one, err := f.named(name)
	if err != nil || !one.file.hidden() {
		return err
	}
	path := filepath.Join(f.autostart[0], one.name)
	text := parse(one.file.without("Hidden"))
	if rest, was := strings.CutPrefix(text.text, linked); was {
		target, rest, _ := strings.Cut(rest, "\n")
		at := target
		if !filepath.IsAbs(at) {
			at = filepath.Join(f.autostart[0], at)
		}
		// The link comes back if the file has nothing that it lacks.
		if led, err := read(at); err == nil && led.text == rest {
			if err := os.Remove(path); err != nil {
				return err
			}
			return os.Symlink(target, path)
		}
		return f.write(one.name, rest)
	}
	if one.below != nil && (one.file.onlyOff() || text.text == one.below.text) {
		return os.Remove(path)
	}
	// systemd also leaves out a file with a yes or no that cannot be told.
	if text.hidden() {
		return fmt.Errorf("%s has a mistake in it and is left as it is.", path)
	}
	return f.write(one.name, text.text)
}

// installed returns the .desktop file of the installed program with this id.
func (f folders) installed(id string) (entry, error) {
	for _, folder := range f.applications {
		var path string
		filepath.WalkDir(folder, func(at string, one fs.DirEntry, err error) error {
			below, _ := filepath.Rel(folder, at)
			if err == nil && !one.IsDir() && strings.ReplaceAll(below, "/", "-") == id+".desktop" {
				path = at
				return filepath.SkipAll
			}
			return nil
		})
		if path != "" {
			return read(path)
		}
	}
	return entry{}, fmt.Errorf("%s is not installed.", shown.Text(id, longestName, 1))
}

// add has an installed program start at login, by a copy of its .desktop file.
func (f folders) add(id string) error {
	if id == "" || strings.ContainsAny(id, "/\x00") || strings.HasPrefix(id, ".") {
		return errors.New(usage)
	}
	one := f.all()[id]
	if f.listed(one) {
		return f.on(one.name)
	}
	file, err := f.installed(id)
	if err != nil {
		return err
	}
	title := cmp.Or(shown.Text(file.value("Name"), longestName, 1), shown.Text(id, longestName, 1))
	if terminal, _ := file.says("Terminal"); terminal {
		return fmt.Errorf("%s runs in a terminal, and nothing would open one at login.", title)
	}
	// What the file says of other desktops and of systemd is not meant for one that is added here.
	copied := parse(file.without("Hidden", "OnlyShowIn", "NotShowIn", "X-systemd-skip"))
	if !copied.starts(f.desktops) {
		return fmt.Errorf("%s cannot be started at login.", title)
	}
	path := filepath.Join(f.autostart[0], id+".desktop")
	// One that only switches off what the computer no longer has is of no use.
	if exists(path) && (one == nil || one.name != id+".desktop" || !one.own || one.below != nil || !one.file.onlyOff()) {
		return fmt.Errorf("%s is there already and is left as it is.", path)
	}
	return f.write(id+".desktop", copied.text)
}
