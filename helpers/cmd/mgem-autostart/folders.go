// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"cmp"
	"context"
	"errors"
	"fmt"
	"io/fs"
	"net/url"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"syscall"
	"time"
	"unicode/utf8"

	"mgem/helpers/internal/desktop"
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

// A line that begins the file of a Flatpak says what is to become of its leave: storedAsk that
// Off stored "ask", which On then takes back, hadAsk that "ask" was there at Off, and
// changedMark that the person has changed the file, which On and Off keep, so that the program
// goes on to ask.
const (
	storedAsk   = "# mgem-stored-ask\n"
	hadAsk      = "# mgem-had-ask\n"
	changedMark = "# mgem-changed\n"
)

// unmarked returns the text of a file without such a line, and the line it had.
func unmarked(text string) (string, string) {
	for _, mark := range []string{storedAsk, hadAsk, changedMark} {
		if rest, found := strings.CutPrefix(text, mark); found {
			return rest, mark
		}
	}
	return text, ""
}

// deepest is how far down installed programs are looked for, since links can lead in a circle.
const deepest = 5

// folders are where the files are looked for, and what judges them.
type folders struct {
	// autostart has the folders with what starts, the person's own first.
	autostart []string
	// applications has the folders with what is installed.
	applications []string
	// desktops has the names of the desktop in use, with colons between them.
	desktops string
	// language is the locale of the texts that the person reads.
	language string
	// environment and generator are what systemd judges the files with.
	environment []string
	generator   string
	// limit is how long the generator may take, and stop ends what runs when this program is told to end.
	limit time.Duration
	stop  context.Context
}

// listFolders returns the folders of the XDG specification in this environment, each with sub
// added. A relative one does not count.
func listFolders(env []string, own, ownUsual, all, allUsual, sub string) []string {
	first := variable(env, own)
	if !filepath.IsAbs(first) {
		first = filepath.Join(variable(env, "HOME"), ownUsual)
	}
	found := []string{filepath.Join(first, sub)}
	for _, folder := range filepath.SplitList(cmp.Or(variable(env, all), allUsual)) {
		if filepath.IsAbs(folder) {
			found = append(found, filepath.Join(folder, sub))
		}
	}
	return found
}

func fromEnvironment(stop context.Context) (folders, error) {
	// What starts is where systemd looks; what is installed is where the programs of the login look.
	systemd, err := systemdEnvironment(stop)
	if err != nil {
		return folders{}, err
	}
	return folders{
		autostart:    listFolders(systemd, "XDG_CONFIG_HOME", ".config", "XDG_CONFIG_DIRS", "/etc/xdg", "autostart"),
		applications: listFolders(os.Environ(), "XDG_DATA_HOME", ".local/share", "XDG_DATA_DIRS", "/usr/local/share:/usr/share", "applications"),
		desktops:     os.Getenv("XDG_CURRENT_DESKTOP"),
		language:     cmp.Or(os.Getenv("LC_ALL"), os.Getenv("LC_MESSAGES"), os.Getenv("LANG")),
		environment:  systemd,
		generator:    generator,
		limit:        10 * time.Second,
		stop:         stop,
	}, nil
}

// found is one program of the autostart folders.
type found struct {
	verdict
	// file is what it is told of by.
	file desktop.Entry
	on   bool
}

// all returns what starts and what would if the person had not switched it off, by stem.
func (f folders) all() (map[string]*found, error) {
	now, err := f.judge(nil)
	if err != nil {
		return nil, err
	}
	all := map[string]*found{}
	add := func(judged map[string]verdict, on bool) {
		for stem, one := range judged {
			if all[stem] != nil {
				continue
			}
			// What systemd starts is listed also where the file cannot be read here, as a very large one.
			file, _ := desktop.Read(filepath.Join(f.autostart[one.place], one.name))
			all[stem] = &found{verdict: one, file: file, on: on}
		}
	}
	add(now, true)
	// What the person's own files switch off is judged again without that.
	lifted := map[string]*string{}
	entries, _ := os.ReadDir(f.autostart[0])
	for _, one := range entries {
		file, err := desktop.Read(filepath.Join(f.autostart[0], one.Name()))
		if _, off := file.Keys["Hidden"]; err != nil || !off {
			continue
		}
		if file.OnlyOff() && f.below(one.Name()) != "" {
			lifted[one.Name()] = nil
		} else {
			text := file.Without("Hidden")
			lifted[one.Name()] = &text
		}
	}
	if len(lifted) > 0 {
		would, err := f.judge(lifted)
		if err != nil {
			return nil, err
		}
		add(would, false)
	}
	return all, nil
}

// below returns the path of the computer's file of this name, or nothing.
func (f folders) below(name string) string {
	for _, folder := range f.autostart[1:] {
		if path := filepath.Join(folder, name); desktop.Exists(path) {
			return path
		}
	}
	return ""
}

// shownProgram is what the Control Panel shows of one.
type shownProgram struct {
	Name    string `json:"name"`
	Title   string `json:"title"`
	Command string `json:"command"`
	Icon    string `json:"icon"`
	On      bool   `json:"on"`
	Lost    string `json:"lost"`
	// Portal is what there is to say of a Flatpak's leave to run in the background, or empty.
	Portal string `json:"portal"`
	// Own is whether it can be changed and deleted. Command is then what it runs, and Line that as it
	// is typed, or empty where it cannot be typed.
	Own  bool   `json:"own"`
	Line string `json:"line"`
}

// handedOver returns a file name as it is listed and taken back. JSON holds only UTF-8, so
// another name is escaped, after a sign that no name has.
func handedOver(name string) string {
	if utf8.ValidString(name) {
		return name
	}
	return "/" + url.PathEscape(name)
}

// listing is what "list" tells: the folders to watch and the programs.
type listing struct {
	Folders  []string       `json:"folders"`
	Programs []shownProgram `json:"programs"`
}

func (f folders) list() ([]shownProgram, error) {
	all, err := f.all()
	if err != nil {
		return nil, err
	}
	f.refused(all)
	said := portalSays(all)
	list := []shownProgram{}
	for stem, one := range all {
		own, line, command := f.own(one), "", shown.Text(one.file.Value("Exec"), longestCommand, 1)
		if own {
			line, command = f.line(one), f.runText(one)
		}
		list = append(list, shownProgram{
			Own:     own,
			Line:    line,
			Name:    handedOver(one.name),
			Title:   f.title(one),
			Command: command,
			Icon:    shown.Text(one.file.Value("Icon"), longestCommand, 1),
			On:      one.on,
			Lost:    one.lost,
			Portal:  said[stem],
		})
	}
	slices.SortFunc(list, func(a, b shownProgram) int {
		return cmp.Or(strings.Compare(strings.ToLower(a.Title), strings.ToLower(b.Title)), strings.Compare(a.Name, b.Name))
	})
	return list, nil
}

// named returns the program of this file name, as listed. It must be listed.
func (f folders) named(given string) (*found, error) {
	name := given
	if escaped, is := strings.CutPrefix(given, "/"); is {
		name, _ = url.PathUnescape(escaped)
	}
	all, err := f.all()
	if err != nil {
		return nil, err
	}
	if one := all[stem(name)]; one != nil && one.name == name {
		return one, nil
	}
	return nil, fmt.Errorf("%s is not among what starts at login.", shown.Text(given, longestName, 1))
}

// lock keeps others from switching until what it returns is called: a switch reads a file and
// then writes it.
func (f folders) lock() (func(), error) {
	if err := os.MkdirAll(f.autostart[0], 0o700); err != nil {
		return nil, err
	}
	folder, err := os.Open(f.autostart[0])
	if err != nil {
		return nil, err
	}
	if err := syscall.Flock(int(folder.Fd()), syscall.LOCK_EX); err != nil {
		folder.Close()
		return nil, err
	}
	return func() { folder.Close() }, nil
}

// write puts a file in the person's own folder.
func (f folders) write(name, text string) error {
	path := filepath.Join(f.autostart[0], name)
	mode := fs.FileMode(0o644)
	if info, err := os.Stat(path); err == nil {
		mode = info.Mode().Perm()
	}
	return whole.Write(path, []byte(text), mode)
}

// off keeps a program from starting, by Hidden=true in a file of the person's own. A Flatpak
// could have the desktop portal write that file anew, so it also has to ask from now on. For
// one that is off already, only that is left to do.
func (f folders) off(given string) error {
	unlock, err := f.lock()
	if err != nil {
		return err
	}
	defer unlock()
	one, err := f.named(given)
	if err != nil {
		return err
	}
	path := filepath.Join(f.autostart[0], one.name)
	// Read before the file is written, which says what was there.
	leave := leaveOf(flatpakID(one))
	defer leave.close()
	var text string
	switch {
	case !one.on:
		own, err := desktop.Read(path)
		if err != nil {
			return fmt.Errorf("%s cannot be read, so it is left as it is.", path)
		}
		text = own.Text
	case !desktop.Exists(path):
		// Only what says that it is off. The computer's file goes on to be the one that tells the rest.
		text = "# Written by MGEM to keep this program from starting at login.\n" + desktop.Group +
			"\nType=Application\nName=" + cmp.Or(one.file.Keys["Name"], shown.Text(stem(one.name), longestName, 1)) +
			"\nHidden=true\n"
	default:
		own, err := desktop.Read(path)
		if err != nil {
			return fmt.Errorf("%s cannot be read, so it is left as it is.", path)
		}
		rest, _ := unmarked(own.Text)
		if text, err = desktop.Parse(rest).SwitchedOff(); err != nil {
			return err
		}
		// A link is not written through: what it leads to may be a file of another program.
		if target, err := os.Readlink(path); err == nil {
			text = linked + target + "\n" + text
		}
	}
	_, had := unmarked(text)
	if one.on {
		// A mark that the file has stays, so that on still knows of it.
		if file, err := desktop.Read(path); err == nil {
			_, had = unmarked(file.Text)
		}
		// Asked of systemd first, so that no file is left that does not do what was asked.
		judged, err := f.judge(map[string]*string{one.name: &text})
		if err != nil {
			return err
		}
		if _, still := judged[stem(one.name)]; still {
			return fmt.Errorf("%s cannot be switched off here; its file is left as it is.",
				shown.Text(one.name, longestName, 1))
		}
		switch {
		case had == changedMark:
			text = changedMark + text
		case leave.value != "ask":
		case had == storedAsk:
			text = storedAsk + text
		default:
			text = hadAsk + text
		}
		if err := f.write(one.name, text); err != nil {
			return err
		}
	}
	if err := f.haveAsk(leave, one.name, text); err != nil {
		return err
	}
	if leave.err != nil {
		return fmt.Errorf("%s is off, but may switch itself on again: %s", f.title(one), leave.why())
	}
	return nil
}

// haveAsk has a Flatpak ask from now on before it writes its file anew, and notes in the file
// of this name, which has this text, that on is to take that back, unless the person has
// changed it. Whether the permission could be set, leave says.
func (f folders) haveAsk(leave *leave, name, text string) error {
	if !leave.ask() {
		return nil
	}
	rest, mark := unmarked(text)
	// A link is left as it is, without the line: its program then goes on to ask.
	if _, err := os.Readlink(filepath.Join(f.autostart[0], name)); leave.err != nil || err == nil || mark == changedMark {
		return nil
	}
	return f.write(name, storedAsk+rest)
}

// on takes back what keeps a program from starting.
func (f folders) on(given string) error {
	unlock, err := f.lock()
	if err != nil {
		return err
	}
	defer unlock()
	one, err := f.named(given)
	if err != nil || one.on {
		return err
	}
	id := flatpakID(one)
	leave := leaveOf(id)
	defer leave.close()
	path := filepath.Join(f.autostart[0], one.name)
	own, err := desktop.Read(path)
	if err != nil {
		return err
	}
	rest, mark := unmarked(own.Text)
	own = desktop.Parse(rest)
	// The mark of a change stays in the file.
	kept := ""
	if mark == changedMark {
		kept = mark
	}
	// What is to be stored, if anything. Another file of the program that is off needs it to ask.
	var back string
	switch {
	case leave.value == "no":
		// To switch it on is to allow it.
		back = "yes"
		if mark == hadAsk || mark == changedMark || f.otherAsks(id, one.name) {
			back = "ask"
		}
	case leave.value == "ask" && mark == storedAsk && !f.otherAsks(id, one.name):
		back = "yes"
	}
	if err := f.switchedOn(path, one.name, own, kept); err != nil {
		return err
	}
	// Where the permission could not be read, nothing is known that could be said of it.
	if back == "" {
		return nil
	}
	if leave.set(back); leave.err == nil {
		return nil
	}
	if leave.value == "no" {
		return fmt.Errorf("%s is on, but may still not run in the background: %s", f.title(one), leave.why())
	}
	return fmt.Errorf("%s is on, but may have to ask before it starts itself: %s", f.title(one), leave.why())
}

// switchedOn writes the person's own file of a name, which is at path, so that it no longer
// keeps the program from starting. own is the file without its mark, and kept the mark that it
// is to go on having, or nothing.
func (f folders) switchedOn(path, name string, own desktop.Entry, kept string) error {
	text := own.Without("Hidden")
	below := f.below(name)
	if rest, was := strings.CutPrefix(text, linked); was {
		target, rest, _ := strings.Cut(rest, "\n")
		at := target
		if !filepath.IsAbs(at) {
			at = filepath.Join(f.autostart[0], at)
		}
		// The link comes back if the file has nothing that it lacks, and is not off itself.
		if led, err := desktop.Read(at); err == nil && led.Without("Hidden") == kept+rest && !led.SaysOff() {
			return whole.Link(target, path)
		}
		return f.write(name, kept+rest)
	}
	if below != "" {
		if computers, err := desktop.Read(below); own.OnlyOff() || err == nil && text == computers.Text {
			return os.Remove(path)
		}
	}
	return f.write(name, kept+text)
}

// installed returns the .desktop file of the installed program with this id.
func (f folders) installed(id string) (desktop.Entry, error) {
	// Folders and files can be links, such as into a folder of dotfiles.
	var find func(folder, before string, depth int) string
	find = func(folder, before string, depth int) string {
		entries, _ := os.ReadDir(folder)
		for _, one := range entries {
			path := filepath.Join(folder, one.Name())
			info, err := os.Stat(path)
			switch {
			case err != nil:
			case info.IsDir() && depth < deepest:
				if found := find(path, before+one.Name()+"-", depth+1); found != "" {
					return found
				}
			case !info.IsDir() && before+one.Name() == id+".desktop":
				return path
			}
		}
		return ""
	}
	for _, folder := range f.applications {
		if path := find(folder, "", 0); path != "" {
			return desktop.Read(path)
		}
	}
	return desktop.Entry{}, fmt.Errorf("%s is not installed.", shown.Text(id, longestName, 1))
}

// whole returns the path to write in place of a program's name that the login finds and systemd
// does not, or the name.
func (f folders) whole(name string) string {
	if name == "" || strings.ContainsAny(name, `/"'\ `) {
		return name
	}
	if path, ok := f.findProgram(name); ok && !strings.ContainsAny(path, `"'\ `) {
		return path
	}
	return name
}

// add has an installed program start at login, by a copy of its .desktop file.
func (f folders) add(id string) error {
	if id == "" || strings.ContainsAny(id, "/\x00") || strings.HasPrefix(id, ".") {
		return errors.New(usage)
	}
	all, err := f.all()
	if err != nil {
		return err
	}
	if one := all[id]; one != nil {
		if !one.on && forbidden(flatpakID(one)) {
			return fmt.Errorf("%s may not run in the background, so it is left off: On on the page allows it.",
				f.title(one))
		}
		return f.on(handedOver(one.name))
	}
	unlock, err := f.lock()
	if err != nil {
		return err
	}
	defer unlock()
	file, err := f.installed(id)
	if err != nil {
		return err
	}
	title := cmp.Or(shown.Text(file.Value("Name"), longestName, 1), shown.Text(id, longestName, 1))
	if terminal, _ := file.Says("Terminal"); terminal {
		return fmt.Errorf("%s runs in a terminal, and nothing would open one at login.", title)
	}
	if flatpak := appID(id, file); forbidden(flatpak) {
		return fmt.Errorf("%s may not run in the background, so it is not added. Security in the Control Panel "+
			"lists it under Permissions, where it can be allowed.", title)
	}
	// What the file says of other desktops and of systemd is not meant for one that is added here.
	copied := desktop.Parse(file.Without("Hidden", "OnlyShowIn", "NotShowIn", "X-systemd-skip"))
	text := copied.Lines(func(line, key string) string {
		if key != "Exec" && key != "TryExec" {
			return line
		}
		_, value, _ := strings.Cut(desktop.Said(line), "=")
		first, rest, spaced := strings.Cut(strings.TrimSpace(value), " ")
		if spaced {
			rest = " " + rest
		}
		return key + "=" + f.whole(first) + rest + "\n"
	})
	name := id + ".desktop"
	judged, err := f.judge(map[string]*string{name: &text})
	if err != nil {
		return err
	}
	if one, starts := judged[id]; !starts || one.place != 0 || one.lost != "" {
		return fmt.Errorf("%s cannot be started at login.", title)
	}
	path := filepath.Join(f.autostart[0], name)
	// One that only switches off what the computer no longer has is of no use.
	if old, err := desktop.Read(path); desktop.Exists(path) && (err != nil || !old.OnlyOff() || f.below(name) != "") {
		return fmt.Errorf("%s is there already and is left as it is.", path)
	}
	return f.write(name, text)
}
