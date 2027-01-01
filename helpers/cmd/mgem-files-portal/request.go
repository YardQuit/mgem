// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"cmp"
	"encoding/json"
	"errors"
	"fmt"
	"net/url"
	"os"
	"path/filepath"
	"slices"
	"strconv"
	"strings"
	"unicode/utf8"

	"mgem/helpers/internal/dbus"
	"mgem/helpers/internal/portal"
	"mgem/helpers/internal/shown"
)

// wish is what the window is given. All of it comes from the program but Asker, which is its ID, and Size.
type wish struct {
	// Way is what is to be chosen: "open" a file, "folder", "save" a file, or "into", a folder for the files that
	// have the Names.
	Way string `json:"way"`
	// Several is whether more than one can be chosen.
	Several bool   `json:"several"`
	Asker   string `json:"asker"`
	Title   string `json:"title"`
	// Folder is where to begin, a path or empty, and Name what the file is called at first.
	Folder  string     `json:"folder"`
	Name    string     `json:"name"`
	Names   []string   `json:"names"`
	Types   []fileType `json:"types"`
	Type    int        `json:"type"`
	Choices []choice   `json:"choices"`
	// Size is how large the window is, or empty for its usual size.
	Size []int `json:"size"`
}

// fileType is a type of files to show: those with a name that one of the Patterns fits, or of one of the Kinds.
type fileType struct {
	Name     string   `json:"name"`
	Patterns []string `json:"patterns"`
	Kinds    []string `json:"kinds"`
}

// choice is something more to choose: one of some options, of which Chosen is the one to begin with. A
// choice without options is a yes or no, with 1 for yes.
type choice struct {
	Label   string   `json:"label"`
	Options []string `json:"options"`
	Chosen  int      `json:"chosen"`
}

// answer is what the window says at its end.
type answer struct {
	// End is "chosen", "left" when the person did not want to, or "locked".
	End string `json:"end"`
	// URIs are the files or folders, Type the place of the type that was in use, or -1, and Chosen has for each
	// choice the place of its option.
	URIs []string `json:"uris"`
	// Reals says for each of them where it led, without a link on the way, when the person was told and answered.
	Reals  []string `json:"reals"`
	Type   int      `json:"type"`
	Chosen []int    `json:"chosen"`
	// Folder and Size are to be kept for the next time.
	Folder string `json:"folder"`
	Size   []int  `json:"size"`
}

// asked is a request as the window is given it, with what the portal knows its parts by.
type asked struct {
	wish wish
	// types are as the program has sent them, and ids has the ID of each choice and then those of its options.
	types []any
	ids   [][]string
}

// How much of a request is taken. What is beyond that is left out, but for choices: a program would miss the answer.
const (
	longestTitle   = 80
	longestName    = 60
	longestLabel   = 120
	mostTypes      = 250
	mostPatterns   = 2000 // of all types together
	longestPattern = 64
	mostChoices    = 20
	mostOptions    = 100
	mostNames      = 1000
)

var errOptions = errors.New("the options cannot be read")

// read returns what a call asks for.
func read(m *dbus.Message) (*asked, error) {
	values, err := m.Plain()
	if err != nil {
		return nil, err
	}
	options, _ := values[4].(map[string]any)
	text := func(name string) string { one, _ := options[name].(string); return one }
	is := func(name string) bool { one, _ := options[name].(bool); return one }
	a := &asked{wish: wish{Asker: portal.Called(m.Body[1].(string)),
		Title: shown.Text(m.Body[3].(string), longestTitle, 1), Folder: path(options["current_folder"]),
		Names: []string{}, Types: []fileType{}, Choices: []choice{}, Size: []int{}}}
	w := &a.wish
	switch m.Member {
	case "OpenFile":
		w.Way, w.Several = "open", is("multiple")
		if is("directory") {
			w.Way = "folder"
		}
	case "SaveFile":
		w.Way, w.Name = "save", shown.FileName(text("current_name"))
		if file := path(options["current_file"]); file != "" {
			w.Folder, w.Name = filepath.Dir(file), shown.FileName(file)
		}
	case "SaveFiles":
		w.Way = "into"
		files, _ := options["files"].([]any)
		if len(files) == 0 || len(files) > mostNames {
			return nil, errors.New("no names of files, or too many")
		}
		for _, one := range files {
			w.Names = append(w.Names, cmp.Or(shown.FileName(path(one)), "file"))
		}
	}
	if w.Way == "open" || w.Way == "save" {
		a.readTypes(options["filters"], options["current_filter"])
	}
	return a, a.readChoices(options["choices"])
}

// path returns a path that is sent as bytes with a zero at the end, or nothing.
func path(value any) string {
	list, _ := value.([]any)
	var text []byte
	for _, one := range list {
		letter, _ := one.(byte)
		if letter == 0 {
			break
		}
		text = append(text, letter)
	}
	return string(text)
}

// readTypes reads the types of files, each a name and its patterns, and the one to begin with. That one can be
// there alone, and then is the only one.
func (a *asked) readTypes(filters, current any) {
	list, _ := filters.([]any)
	if len(list) == 0 && current != nil {
		list = []any{current}
	}
	kinds, room := map[string][]string{}, mostPatterns
	for _, one := range list[:min(len(list), mostTypes)] {
		if kind, ok := readType(one, kinds, &room); ok {
			if current != nil && fmt.Sprint(one) == fmt.Sprint(current) {
				a.wish.Type = len(a.types)
			}
			a.types = append(a.types, one)
			a.wish.Types = append(a.wish.Types, kind)
		}
	}
}

// readType reads one type. It looks up each of its kinds once, as found keeps them, and takes as many patterns as
// there is room for.
func readType(value any, found map[string][]string, room *int) (fileType, bool) {
	parts, _ := value.([]any)
	if len(parts) != 2 {
		return fileType{}, false
	}
	name, _ := parts[0].(string)
	list, _ := parts[1].([]any)
	kind := fileType{Name: cmp.Or(shown.Text(name, longestName, 1), "Files"), Patterns: []string{}, Kinds: []string{}}
	list = list[:min(len(list), *room)]
	*room -= len(list)
	named := map[string]bool{}
	for _, one := range list {
		pair, _ := one.([]any)
		if len(pair) != 2 {
			return fileType{}, false
		}
		pattern, _ := pair[1].(string)
		switch {
		case utf8.RuneCountInString(pattern) > longestPattern:
		case pair[0] == uint32(0):
			kind.Patterns = append(kind.Patterns, pattern)
		case pair[0] == uint32(1) && !named[pattern]:
			named[pattern] = true
			if found[pattern] == nil {
				found[pattern] = known().of(pattern)
			}
			kind.Kinds = append(kind.Kinds, found[pattern]...)
		}
	}
	slices.Sort(kind.Kinds)
	kind.Kinds = slices.Compact(kind.Kinds)
	return kind, true
}

// readChoices reads what more there is to choose, each an ID and a label, the same of its options, and the ID of
// the one to begin with.
func (a *asked) readChoices(value any) error {
	list, _ := value.([]any)
	if value != nil && list == nil || len(list) > mostChoices {
		return errOptions
	}
	for _, one := range list {
		parts, _ := one.([]any)
		if len(parts) != 4 {
			return errOptions
		}
		id, _ := parts[0].(string)
		label, _ := parts[1].(string)
		options, _ := parts[2].([]any)
		first, _ := parts[3].(string)
		if len(options) > mostOptions {
			return errOptions
		}
		c, ids := choice{Label: shown.Text(label, longestLabel, 1), Options: []string{}}, []string{id}
		if len(options) == 0 {
			ids = append(ids, "false", "true")
		}
		for _, option := range options {
			pair, _ := option.([]any)
			if len(pair) != 2 {
				return errOptions
			}
			id, _ := pair[0].(string)
			label, _ := pair[1].(string)
			ids = append(ids, id)
			c.Options = append(c.Options, shown.Text(label, longestName, 1))
		}
		c.Chosen = max(0, slices.Index(ids[1:], first))
		a.wish.Choices = append(a.wish.Choices, c)
		a.ids = append(a.ids, ids)
	}
	return nil
}

var (
	errAnswer = errors.New("the window has chosen what there is not")
	errTurned = errors.New("what was chosen leads elsewhere by now")
)

// local returns the path of an address as GIO writes it, also of a name that is no text, and whether it is one.
func local(uri string) (string, bool) {
	one, err := url.Parse(uri)
	if err != nil || one.Scheme != "file" || one.Host != "" || one.RawQuery != "" || one.Fragment != "" ||
		!filepath.IsAbs(one.Path) || strings.Contains(one.Path, "\x00") {
		return "", false
	}
	return filepath.Clean(one.Path), true
}

// meant returns what a program is given for a path that led to real when the person answered, or nothing when that no
// longer holds. For a link it is real itself, so that it does not matter any more where the link is turned to.
func meant(path, real string) string {
	if isLink(path) {
		path = real
	}
	folder, err := filepath.EvalSymlinks(filepath.Dir(path))
	if err != nil || filepath.Join(folder, filepath.Base(path)) != real || isLink(path) {
		return ""
	}
	return path
}

// isLink reports whether there is a link at a path.
func isLink(path string) bool {
	info, err := os.Lstat(path)
	return err == nil && info.Mode()&os.ModeSymlink != 0
}

// result is what the portal is told of what was chosen.
func (a *asked) result(given answer) (dbus.Dict, error) {
	if given.End != "chosen" || len(given.URIs) == 0 || len(given.URIs) > 1 && !a.wish.Several ||
		len(given.Reals) != len(given.URIs) || len(given.Chosen) != len(a.ids) || given.Type >= len(a.types) {
		return nil, errAnswer
	}
	paths := make([]string, len(given.URIs))
	for i, uri := range given.URIs {
		path, ok := local(uri)
		real, realOk := local(given.Reals[i])
		if !ok || !realOk {
			return nil, errAnswer
		}
		if paths[i] = meant(path, real); paths[i] == "" {
			return nil, errTurned
		}
	}
	if a.wish.Way == "into" {
		paths = free(paths[0], a.wish.Names)
	}
	uris := make([]string, len(paths))
	for i, one := range paths {
		uris[i] = (&url.URL{Scheme: "file", Path: one}).String()
	}
	result := dbus.Dict{"uris": uris}
	if a.wish.Way == "open" || a.wish.Way == "folder" {
		// Without it a program in a sandbox could only read what it is given, and not save it again. The window says so.
		result["writable"] = true
	}
	if given.Type >= 0 {
		kind, err := sent("(sa(us))", a.types[given.Type])
		if err != nil {
			return nil, err
		}
		result["current_filter"] = kind
	}
	if len(a.ids) > 0 {
		pairs := []any{}
		for i, ids := range a.ids {
			if given.Chosen[i] < 0 || given.Chosen[i] >= len(ids)-1 {
				return nil, errAnswer
			}
			pairs = append(pairs, []any{ids[0], ids[given.Chosen[i]+1]})
		}
		choices, err := sent("a(ss)", pairs)
		if err != nil {
			return nil, err
		}
		result["choices"] = choices
	}
	return result, nil
}

// sent returns a value of this type as it can be sent, of one as Plain returns it.
func sent(kind string, value any) (any, error) {
	body, err := dbus.Arguments(kind, []any{numbered(value)})
	if err != nil {
		return nil, err
	}
	return body[0], nil
}

// numbered returns a value with its numbers as dbus.Arguments takes them.
func numbered(value any) any {
	switch value := value.(type) {
	case uint32:
		return json.Number(strconv.FormatUint(uint64(value), 10))
	case []any:
		list := make([]any, len(value))
		for i, one := range value {
			list[i] = numbered(one)
		}
		return list
	}
	return value
}

// free returns paths in a folder for files with these names, where there is nothing yet. A name that is there or that
// comes twice gets a number.
func free(folder string, names []string) []string {
	taken := map[string]bool{}
	var paths []string
	for _, name := range names {
		path := filepath.Join(folder, name)
		for number := 2; taken[path] || exists(path); number++ {
			path = filepath.Join(folder, shown.Numbered(name, number))
		}
		taken[path] = true
		paths = append(paths, path)
	}
	return paths
}

// exists reports whether there is anything at a path, also a link that leads nowhere. What cannot be told is not
// written over by that: the program cannot reach it either.
func exists(path string) bool {
	_, err := os.Lstat(path)
	return err == nil
}
