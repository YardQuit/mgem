// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"bytes"
	"cmp"
	"errors"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"slices"
	"strconv"
	"strings"
)

// Which files start is not judged here but by systemd's own generator, which is what starts
// them. It is run on a view of the autostart folders, in a folder of its own.
const (
	generator   = "/usr/lib/systemd/user-generators/systemd-xdg-autostart-generator"
	environment = "/usr/lib/systemd/user-environment-generators/30-systemd-environment-d-generator"
	condition   = "systemd-xdg-autostart-condition"
	// What the generator says of an entry whose program it cannot find.
	noProgram = ": not generating unit, executable specified in Exec= does not exist."
)

var quoted = regexp.MustCompile(`"(?:[^"\\]|\\.)*"`)

// verdict is what systemd makes of one program.
type verdict struct {
	// place is the number of the folder that holds the file that decides, and name its name there.
	place int
	name  string
	// lost is that the program in Exec is not where systemd looks, so that it does not start.
	lost bool
}

// systemdEnvironment returns what systemd starts its generators with, which is not what the
// login has: what the person's systemd was started with and what environment.d says. Without a
// systemd to ask it is the environment of this program.
func systemdEnvironment() []string {
	manager, err := exec.Command("systemctl", "show", "--property=MainPID", "--value",
		fmt.Sprintf("user@%d.service", os.Getuid())).Output()
	if err != nil {
		return os.Environ()
	}
	data, err := os.ReadFile("/proc/" + strings.TrimSpace(string(manager)) + "/environ")
	if err != nil {
		return os.Environ()
	}
	env := strings.Split(strings.TrimRight(string(data), "\x00"), "\x00")
	reader := exec.Command(environment)
	reader.Env = env
	if more, err := reader.Output(); err == nil {
		env = append(env, strings.Split(strings.TrimSpace(string(more)), "\n")...)
	}
	return env
}

// variable returns the value of a variable in an environment, the last that is there.
func variable(env []string, name string) string {
	for _, one := range slices.Backward(env) {
		if value, found := strings.CutPrefix(one, name+"="); found {
			return value
		}
	}
	return ""
}

// stem returns what systemd tells one autostart file from another by.
func stem(name string) string { return strings.TrimSuffix(name, ".desktop") }

// judge returns the programs that start on this desktop or would if their program were there,
// by the stems of their files. A file of the person's folder that changed names is judged with
// that text, and left out where the text is nil.
func (f folders) judge(changed map[string]*string) (map[string]verdict, error) {
	root, err := os.MkdirTemp(cmp.Or(os.Getenv("XDG_RUNTIME_DIR"), os.TempDir()), "mgem-autostart-*")
	if err != nil {
		return nil, err
	}
	defer os.RemoveAll(root)
	view := make([]string, len(f.autostart))
	for place, folder := range f.autostart {
		view[place] = filepath.Join(root, strconv.Itoa(place))
		into := filepath.Join(view[place], "autostart")
		if err := os.MkdirAll(into, 0o700); err != nil {
			return nil, err
		}
		names := map[string]*string{}
		entries, _ := os.ReadDir(folder)
		for _, one := range entries {
			names[one.Name()] = nil
		}
		if place == 0 {
			for name, text := range changed {
				names[name] = text
			}
		}
		for name, text := range names {
			path := filepath.Join(into, name)
			_, given := changed[name]
			switch {
			case place == 0 && text != nil:
				err = os.WriteFile(path, []byte(*text), 0o600)
			case place == 0 && given:
			default:
				err = os.Symlink(filepath.Join(folder, name), path)
			}
			if err != nil {
				return nil, err
			}
		}
	}
	units := filepath.Join(root, "units")
	var said bytes.Buffer
	run := exec.Command(f.generator, units, units, units)
	run.Env = append(slices.Clone(f.environment), "XDG_CONFIG_HOME="+view[0], "XDG_CONFIG_DIRS="+strings.Join(view[1:], ":"),
		"SYSTEMD_LOG_LEVEL=info", "SYSTEMD_LOG_TARGET=console", "SYSTEMD_LOG_COLOR=0")
	run.Stderr = &said
	if err := os.Mkdir(units, 0o700); err != nil {
		return nil, err
	}
	if err := run.Run(); err != nil {
		return nil, errors.New("systemd cannot say what starts: " + err.Error())
	}
	found := map[string]verdict{}
	// Returns where a file of the view is.
	where := func(path string) (verdict, bool) {
		below, err := filepath.Rel(root, path)
		if err != nil {
			return verdict{}, false
		}
		number, name, _ := strings.Cut(below, "/autostart/")
		place, err := strconv.Atoi(number)
		return verdict{place: place, name: name}, err == nil && name != ""
	}
	files, _ := filepath.Glob(filepath.Join(units, "*.service"))
	for _, file := range files {
		data, err := os.ReadFile(file)
		if err != nil {
			return nil, err
		}
		var one verdict
		known, shownHere := false, true
		for line := range strings.Lines(string(data)) {
			line = strings.TrimSuffix(line, "\n")
			if path, is := strings.CutPrefix(line, "SourcePath="); is {
				one, known = where(strings.ReplaceAll(path, "%%", "%"))
			}
			// The other conditions are about how a program of GNOME or KDE is set up just now.
			if command, is := strings.CutPrefix(line, "ExecCondition="); is {
				program, words, _ := strings.Cut(command, " ")
				if filepath.Base(program) == condition {
					var given []string
					for _, word := range quoted.FindAllString(words, -1) {
						text, err := strconv.Unquote(word)
						if err != nil {
							text = strings.Trim(word, `"`)
						}
						given = append(given, text)
					}
					shownHere = f.shownHere(program, given...)
				}
			}
		}
		if known && shownHere {
			found[stem(one.name)] = one
		}
	}
	for line := range strings.Lines(said.String()) {
		path, is := strings.CutSuffix(strings.TrimSuffix(line, "\n"), noProgram)
		if one, known := where(path); is && known {
			file, err := read(path)
			if err == nil && f.shownHere(filepath.Join("/usr/lib/systemd", condition),
				strings.ReplaceAll(file.value("OnlyShowIn"), ";", ":"), strings.ReplaceAll(file.value("NotShowIn"), ";", ":")) {
				one.lost = true
				found[stem(one.name)] = one
			}
		}
	}
	return found, nil
}

// shownHere asks systemd whether what is for these desktops, and not for those, is for this one.
func (f folders) shownHere(program string, lists ...string) bool {
	ask := exec.Command(program, lists...)
	ask.Env = append(os.Environ(), "XDG_CURRENT_DESKTOP="+f.desktops)
	return ask.Run() == nil
}
