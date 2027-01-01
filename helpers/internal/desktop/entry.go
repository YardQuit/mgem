// SPDX-License-Identifier: GPL-3.0-or-later

// Package desktop reads .desktop files.
package desktop

import (
	"errors"
	"io"
	"io/fs"
	"maps"
	"os"
	"slices"
	"strings"
	"syscall"
)

// Largest is the most that is read of a .desktop file.
const Largest = 256 << 10

const (
	Group = "[Desktop Entry]"
	// mark is the sign of the byte order.
	mark = "\ufeff"
)

// Entry is what counts of a .desktop file.
type Entry struct {
	// Text is the whole file.
	Text string
	// Keys has the values of the group Desktop Entry, as they are written.
	Keys map[string]string
}

// Read returns the file at path, which may be a link. Only a plain file is read.
func Read(path string) (Entry, error) {
	// Opening a pipe would wait for someone to write to it.
	file, err := os.OpenFile(path, os.O_RDONLY|syscall.O_NONBLOCK, 0)
	if err != nil {
		return Entry{}, err
	}
	defer file.Close()
	info, err := file.Stat()
	if err != nil {
		return Entry{}, err
	}
	if !info.Mode().IsRegular() {
		return Entry{}, errors.New(path + " is not a file")
	}
	data, err := io.ReadAll(io.LimitReader(file, Largest+1))
	if err == nil && len(data) > Largest {
		err = errors.New(path + " is too large")
	}
	if err != nil {
		return Entry{}, err
	}
	return Parse(string(data)), nil
}

func Parse(text string) Entry {
	e := Entry{Text: text, Keys: map[string]string{}}
	inGroup := false
	// An editor can put a sign of the byte order first, which systemd reads past.
	for line := range strings.Lines(strings.TrimPrefix(text, mark)) {
		line = strings.TrimSpace(line)
		if strings.HasPrefix(line, "[") {
			inGroup = line == Group
			continue
		}
		key, value, found := strings.Cut(line, "=")
		if !inGroup || !found || strings.HasPrefix(line, "#") {
			continue
		}
		key, value = strings.TrimSpace(key), strings.TrimSpace(value)
		// systemd takes the first of a text and the last of a yes or no.
		if _, known := e.Keys[key]; !known || key == "Hidden" || key == "X-systemd-skip" {
			e.Keys[key] = value
		}
	}
	return e
}

// Value returns a text of the entry with its escapes undone.
func (e Entry) Value(key string) string {
	return strings.NewReplacer(`\s`, " ", `\n`, "\n", `\t`, "\t", `\r`, "\r", `\\`, `\`).Replace(e.Keys[key])
}

// Localized returns the key that has the text of key in the language of locale, such as
// "sv_SE.UTF-8", or key where there is none.
func (e Entry) Localized(key, locale string) string {
	locale, modifier, _ := strings.Cut(locale, "@")
	locale, _, _ = strings.Cut(locale, ".")
	language, _, _ := strings.Cut(locale, "_")
	tried := []string{locale, language}
	if modifier != "" {
		tried = []string{locale + "@" + modifier, locale, language + "@" + modifier, language}
	}
	for _, one := range tried {
		if _, there := e.Keys[key+"["+one+"]"]; there && one != "" {
			return key + "[" + one + "]"
		}
	}
	return key
}

// With returns the file with these values for keys of the group Desktop Entry, as they are to
// be written. A line that had the key is changed where it is; a new one goes under the name of
// the group.
func (e Entry) With(values map[string]string) string {
	put := map[string]bool{}
	var added strings.Builder
	for _, key := range slices.Sorted(maps.Keys(values)) {
		if _, there := e.Keys[key]; !there {
			added.WriteString(key + "=" + values[key] + "\n")
		}
	}
	return e.Lines(func(line, key string) string {
		if strings.TrimSpace(strings.TrimPrefix(line, mark)) == Group && added.Len() > 0 {
			line = strings.TrimSuffix(line, "\n") + "\n" + added.String()
			added.Reset()
		}
		value, changed := values[key]
		if !changed {
			return line
		}
		// A key that stands twice is left once: which of the two counts differs.
		if put[key] {
			return ""
		}
		put[key] = true
		return key + "=" + value + "\n"
	})
}

// Says returns a yes or no. One that is neither counts as broken.
func (e Entry) Says(key string) (yes, broken bool) {
	value, found := e.Keys[key]
	switch strings.ToLower(value) {
	case "1", "yes", "y", "true", "t", "on":
		return true, false
	case "0", "no", "n", "false", "f", "off":
		return false, false
	}
	return false, found
}

// SaysOff reports whether the file itself says that nothing is to be started.
func (e Entry) SaysOff() bool {
	off, broken := e.Says("Hidden")
	return off || broken
}

// Lines calls change for each line of the file, with the key of a line in the group Desktop
// Entry and "" for any other, and returns the file with what it returned.
func (e Entry) Lines(change func(line, key string) string) string {
	var out strings.Builder
	inGroup := false
	for line := range strings.Lines(e.Text) {
		trimmed, key := strings.TrimSpace(strings.TrimPrefix(line, mark)), ""
		if strings.HasPrefix(trimmed, "[") {
			inGroup = trimmed == Group
		} else if name, _, found := strings.Cut(trimmed, "="); found && inGroup && !strings.HasPrefix(trimmed, "#") {
			key = strings.TrimSpace(name)
		}
		out.WriteString(change(line, key))
	}
	return out.String()
}

// Without returns the file without these keys.
func (e Entry) Without(keys ...string) string {
	return e.Lines(func(line, key string) string {
		if slices.Contains(keys, key) {
			return ""
		}
		return line
	})
}

// SwitchedOff returns the file with Hidden=true. A line that had Hidden is changed where it
// is; a new one goes right under the name of the group, so that taking it away gives the file
// back as it was.
func (e Entry) SwitchedOff() (string, error) {
	const off = "Hidden=true\n"
	_, there := e.Keys["Hidden"]
	put := false
	text := e.Lines(func(line, key string) string {
		switch {
		case key == "Hidden":
			put = true
			return off
		case !there && !put && strings.TrimSpace(strings.TrimPrefix(line, mark)) == Group:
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

// OnlyOff reports whether the file says nothing but that a program is not to start, as the one
// that is written over a file of the computer.
func (e Entry) OnlyOff() bool {
	for line := range strings.Lines(strings.TrimPrefix(e.Text, mark)) {
		line = strings.TrimSpace(line)
		key, _, _ := strings.Cut(line, "=")
		key, _, _ = strings.Cut(strings.TrimSpace(key), "[")
		said := line != "" && line != Group && !strings.HasPrefix(line, "#")
		if said && !slices.Contains([]string{"Type", "Name", "Hidden"}, key) {
			return false
		}
	}
	return true
}

// Exists reports whether there is anything at path, also a link that leads nowhere.
func Exists(path string) bool {
	_, err := os.Lstat(path)
	return !errors.Is(err, fs.ErrNotExist)
}
