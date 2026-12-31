// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"errors"
	"io"
	"io/fs"
	"os"
	"os/exec"
	"slices"
	"strings"
	"syscall"
)

// largest is the most that is read of a .desktop file.
const largest = 256 << 10

const group = "[Desktop Entry]"

// entry is what counts of a .desktop file.
type entry struct {
	// text is the whole file.
	text string
	// keys has the values of the group Desktop Entry, as they are written.
	keys map[string]string
}

// read returns the file at path, which may be a link. Only a plain file is read.
func read(path string) (entry, error) {
	// Opening a pipe would wait for someone to write to it.
	file, err := os.OpenFile(path, os.O_RDONLY|syscall.O_NONBLOCK, 0)
	if err != nil {
		return entry{}, err
	}
	defer file.Close()
	info, err := file.Stat()
	if err != nil {
		return entry{}, err
	}
	if !info.Mode().IsRegular() {
		return entry{}, errors.New(path + " is not a file")
	}
	data, err := io.ReadAll(io.LimitReader(file, largest+1))
	if err == nil && len(data) > largest {
		err = errors.New(path + " is too large")
	}
	if err != nil {
		return entry{}, err
	}
	return parse(string(data)), nil
}

func parse(text string) entry {
	e := entry{text: text, keys: map[string]string{}}
	inGroup := false
	for line := range strings.Lines(text) {
		line = strings.TrimSpace(line)
		if strings.HasPrefix(line, "[") {
			inGroup = line == group
			continue
		}
		key, value, found := strings.Cut(line, "=")
		if !inGroup || !found || strings.HasPrefix(line, "#") {
			continue
		}
		key, value = strings.TrimSpace(key), strings.TrimSpace(value)
		// systemd takes the first of a text and the last of a yes or no.
		if _, known := e.keys[key]; !known || key == "Hidden" || key == "X-systemd-skip" {
			e.keys[key] = value
		}
	}
	return e
}

// value returns a text of the entry with its escapes undone.
func (e entry) value(key string) string {
	return strings.NewReplacer(`\s`, " ", `\n`, "\n", `\t`, "\t", `\r`, "\r", `\\`, `\`).Replace(e.keys[key])
}

// says returns a yes or no. One that is neither counts as broken.
func (e entry) says(key string) (yes, broken bool) {
	value, found := e.keys[key]
	switch strings.ToLower(value) {
	case "1", "yes", "y", "true", "t", "on":
		return true, false
	case "0", "no", "n", "false", "f", "off":
		return false, false
	}
	return false, found
}

// hidden reports whether the file says that nothing is to be started. So does one with a yes or
// no that cannot be told, which systemd leaves out.
func (e entry) hidden() bool {
	hidden, broken := e.says("Hidden")
	_, unclear := e.says("X-systemd-skip")
	return hidden || broken || unclear
}

// starts reports whether systemd would start this on a desktop of these names, if the file were
// not hidden.
func (e entry) starts(desktops []string) bool {
	if skip, _ := e.says("X-systemd-skip"); skip || e.keys["Type"] != "Application" {
		return false
	}
	if tried := e.value("TryExec"); tried != "" && !runs(tried) {
		return false
	}
	return runs(program(e.value("Exec"))) && shownIn(desktops, names(e.value("OnlyShowIn")), names(e.value("NotShowIn")))
}

// runs reports whether there is a program of this name or at this path.
func runs(name string) bool {
	if name == "" {
		return false
	}
	_, err := exec.LookPath(name)
	// One that is found beside the folder that is in use is there too.
	return err == nil || errors.Is(err, exec.ErrDot)
}

// program returns the first word of an Exec line.
func program(line string) string {
	line = strings.TrimSpace(line)
	if rest, quoted := strings.CutPrefix(line, `"`); quoted {
		word, _, closed := strings.Cut(rest, `"`)
		if !closed {
			return ""
		}
		return word
	}
	word, _, _ := strings.Cut(line, " ")
	return word
}

func names(list string) []string {
	return slices.DeleteFunc(strings.Split(list, ";"), func(name string) bool { return name == "" })
}

// shownIn is the rule of OnlyShowIn and NotShowIn: the first of the desktop's names that is in
// either list decides.
func shownIn(desktops, only, not []string) bool {
	for _, desktop := range desktops {
		if slices.Contains(only, desktop) {
			return true
		}
		if slices.Contains(not, desktop) {
			return false
		}
	}
	return len(only) == 0
}

// lines calls change for each line of the file, with the key of a line in the group Desktop
// Entry and "" for any other, and returns the file with what it returned.
func (e entry) lines(change func(line, key string) string) string {
	var out strings.Builder
	inGroup := false
	for line := range strings.Lines(e.text) {
		trimmed, key := strings.TrimSpace(line), ""
		if strings.HasPrefix(trimmed, "[") {
			inGroup = trimmed == group
		} else if name, _, found := strings.Cut(trimmed, "="); found && inGroup && !strings.HasPrefix(trimmed, "#") {
			key = strings.TrimSpace(name)
		}
		out.WriteString(change(line, key))
	}
	return out.String()
}

// without returns the file without these keys.
func (e entry) without(keys ...string) string {
	return e.lines(func(line, key string) string {
		if slices.Contains(keys, key) {
			return ""
		}
		return line
	})
}

// switchedOff returns the file with Hidden=true. A line that had Hidden is changed where it
// is; a new one goes right under the name of the group, so that taking it away gives the file
// back as it was.
func (e entry) switchedOff() (string, error) {
	const off = "Hidden=true\n"
	_, there := e.keys["Hidden"]
	put := false
	text := e.lines(func(line, key string) string {
		switch {
		case key == "Hidden":
			put = true
			return off
		case !there && !put && strings.TrimSpace(line) == group:
			put = true
			return strings.TrimSuffix(line, "\n") + "\n" + off
		}
		return line
	})
	if !put {
		return "", errors.New("the file has no [Desktop Entry]")
	}
	return text, nil
}

// onlyOff reports whether the file says nothing but that a program is not to start, as the one
// that is written over a file of the computer.
func (e entry) onlyOff() bool {
	for line := range strings.Lines(e.text) {
		line = strings.TrimSpace(line)
		key, _, _ := strings.Cut(line, "=")
		key, _, _ = strings.Cut(strings.TrimSpace(key), "[")
		said := line != "" && line != group && !strings.HasPrefix(line, "#")
		if said && !slices.Contains([]string{"Type", "Name", "Hidden"}, key) {
			return false
		}
	}
	return true
}

// exists reports whether there is anything at path, also a link that leads nowhere.
func exists(path string) bool {
	_, err := os.Lstat(path)
	return !errors.Is(err, fs.ErrNotExist)
}
