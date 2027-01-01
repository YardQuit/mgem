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

// blanks are what systemd takes off the ends of a line, a key and a value.
const blanks = " \t\n\r"

// firstLine returns how many bytes the first line of text takes with what ends it: a line
// break, a carriage return or a NUL, and those of the three that follow without one of them
// coming twice. A NUL ends the run.
func firstLine(text string) (line, whole int) {
	line = strings.IndexAny(text, "\n\r\x00")
	if line < 0 {
		return len(text), len(text)
	}
	seen := ""
	for whole = line; whole < len(text); whole++ {
		one := text[whole : whole+1]
		if !strings.Contains("\n\r\x00", one) || strings.Contains(seen, one) || strings.Contains(seen, "\x00") {
			break
		}
		seen += one
	}
	return line, whole
}

// parts calls take for each line of text as systemd reads it: raw is what stands in the file,
// and said what it says, without the blanks around it. A line that ends in a backslash goes on
// in the next one, and a comment says nothing, also inside such a line.
func parts(text string, take func(raw, said string)) {
	// A line can go on through the whole file, so neither is built up by adding strings.
	var said strings.Builder
	// systemd reads past one sign of the byte order, which an editor can put first.
	marked := false
	// from and to are where the line that is being read begins and ends in the text.
	from, to := 0, 0
	for to < len(text) {
		line, whole := firstLine(text[to:])
		one := text[to : to+line]
		to += whole
		if start := strings.TrimLeft(one, blanks); start != "" && (start[0] == '#' || start[0] == ';') {
			if said.Len() == 0 {
				take(text[from:to], "")
				from = to
			}
			continue
		}
		if !marked {
			one, marked = strings.CutPrefix(one, mark)
		}
		if (len(one)-len(strings.TrimRight(one, `\`)))%2 != 0 {
			said.WriteString(one[:len(one)-1])
			said.WriteByte(' ')
			continue
		}
		said.WriteString(one)
		take(text[from:to], strings.Trim(said.String(), blanks))
		said.Reset()
		from = to
	}
	if from < to {
		take(text[from:], strings.Trim(said.String(), blanks))
	}
}

// ending returns what ends the last of the lines in raw, or a line break where nothing does. A
// line that is put in their place, or right after them, ends the same, so that it does not run
// together with the line break of the next one.
func ending(raw string) string {
	if end := raw[len(strings.TrimRight(raw, "\n\r\x00")):]; end != "" {
		return end
	}
	return "\n"
}

// followed returns raw with these lines after it.
func followed(raw string, lines ...string) string {
	end := ending(raw)
	out := strings.TrimSuffix(raw, end) + end
	for _, line := range lines {
		out += line + end
	}
	return out
}

// Said returns what a line that Lines gives says, as systemd reads it.
func Said(raw string) string {
	found := ""
	parts(raw, func(_, said string) { found += said })
	return found
}

func Parse(text string) Entry {
	e := Entry{Text: text, Keys: map[string]string{}}
	inGroup := false
	parts(text, func(_, line string) {
		if strings.HasPrefix(line, "[") {
			inGroup = line == Group
			return
		}
		key, value, found := strings.Cut(line, "=")
		if !inGroup || !found {
			return
		}
		key, value = strings.Trim(key, blanks), strings.Trim(value, blanks)
		// systemd takes the first of a text and the last of a yes or no.
		if _, known := e.Keys[key]; !known || key == "Hidden" || key == "X-systemd-skip" {
			e.Keys[key] = value
		}
	})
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
	var added []string
	for _, key := range slices.Sorted(maps.Keys(values)) {
		if _, there := e.Keys[key]; !there {
			added = append(added, key+"="+values[key])
		}
	}
	return e.Lines(func(line, key string) string {
		if key == "" && len(added) > 0 && Said(line) == Group {
			line, added = followed(line, added...), nil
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
		return key + "=" + value + ending(line)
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

// Lines calls change for each line of the file as systemd reads it, with the key of a line in
// the group Desktop Entry and "" for any other, and returns the file with what it returned. A
// line that goes on in others is given with them.
func (e Entry) Lines(change func(line, key string) string) string {
	var out strings.Builder
	inGroup := false
	parts(e.Text, func(raw, said string) {
		key := ""
		if strings.HasPrefix(said, "[") {
			inGroup = said == Group
		} else if name, _, found := strings.Cut(said, "="); found && inGroup {
			key = strings.Trim(name, blanks)
		}
		out.WriteString(change(raw, key))
	})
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
	const off = "Hidden=true"
	_, there := e.Keys["Hidden"]
	put := false
	text := e.Lines(func(line, key string) string {
		switch {
		case key == "Hidden":
			put = true
			return off + ending(line)
		case !there && !put && Said(line) == Group:
			put = true
			return followed(line, off)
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
	only := true
	parts(e.Text, func(_, line string) {
		key, _, _ := strings.Cut(line, "=")
		key, _, _ = strings.Cut(strings.Trim(key, blanks), "[")
		if line != "" && line != Group && !slices.Contains([]string{"Type", "Name", "Hidden"}, key) {
			only = false
		}
	})
	return only
}

// Exists reports whether there is anything at path, also a link that leads nowhere.
func Exists(path string) bool {
	_, err := os.Lstat(path)
	return !errors.Is(err, fs.ErrNotExist)
}
