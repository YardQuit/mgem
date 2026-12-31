// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"bytes"
	"context"
	"errors"
	"os"
	"path/filepath"
	"regexp"
	"slices"
	"strconv"
	"strings"
	"syscall"

	"mgem/helpers/internal/whole"
)

// mostKept is how many fingerprints of one computer are told of.
const mostKept = 4

// fingerprint is that of a computer, with the kind of its key.
type fingerprint struct {
	Kind  string `json:"kind"`
	Print string `json:"print"`
}

// What ssh-keygen prints of a line that stands for a computer, and then of the key there.
var (
	foundLine = regexp.MustCompile(`^# Host .* found: line (\d+) ?([A-Z]*)$`)
	keptLine  = regexp.MustCompile(`^\S+ ([A-Z0-9-]+) (SHA256:[A-Za-z0-9+/]{43})`)
)

// The marks of a line whose key is that of somebody who signs those of computers, and of one that was taken back.
const signer, takenBack = "CA", "REVOKED"

// entry is a line of a file of fingerprints that stands for the computer.
type entry struct {
	fingerprint
	// path is where the file really lies, and line the number of the line there, counted from 1.
	path string
	line int
	mark string
}

// marked returns the lines with a mark, or with an empty one those without any.
func marked(all []entry, mark string) []entry {
	return slices.DeleteFunc(slices.Clone(all), func(one entry) bool { return one.mark != mark })
}

// entries returns the lines of a file that stand for the computer, by its name, a pattern or a hash. It fails when that
// cannot be found out.
func (e *errand) entries(stopping context.Context, path string) ([]entry, error) {
	path, err := filepath.EvalSymlinks(path)
	if err != nil {
		return nil, err
	}
	var out strings.Builder
	ended := e.run(stopping, &out, nil, keygenProgram, "-l", "-E", "sha256", "-F", e.to.keptAs(), "-f", path)
	// It ends with 1 when it finds nothing, and when it passes over a line that is none, as ssh does.
	if ended.code != 0 && ended.code != 1 {
		return nil, errors.New(path + " cannot be read.")
	}
	var all []entry
	for line := range strings.Lines(out.String()) {
		line = strings.TrimSpace(line)
		if parts := foundLine.FindStringSubmatch(line); parts != nil {
			number, _ := strconv.Atoi(parts[1])
			all = append(all, entry{path: path, line: number, mark: parts[2]})
		} else if parts := keptLine.FindStringSubmatch(line); parts != nil && len(all) > 0 {
			all[len(all)-1].fingerprint = fingerprint{Kind: parts[1], Print: parts[2]}
		}
	}
	return all, nil
}

// known returns what all files of fingerprints that the settings name have for the computer.
func (e *errand) known(stopping context.Context) ([]entry, error) {
	var all []entry
	for _, path := range e.to.files {
		about, err := os.Stat(path)
		switch {
		case errors.Is(err, os.ErrNotExist), errors.Is(err, syscall.ENOTDIR):
			continue
		case err != nil:
			return nil, err
		case about.IsDir(), path == os.DevNull:
			continue
		}
		found, err := e.entries(stopping, path)
		if err != nil {
			return nil, err
		}
		all = append(all, found...)
	}
	return all, nil
}

// forget takes away the fingerprints of the computer from the files with one that does not hold any more.
func (e *errand) forget(stopping context.Context) {
	for _, path := range e.offending {
		if err := e.takeAway(stopping, path); err != nil {
			e.trouble = err.Error()
			break
		}
	}
	e.offending = nil
}

// takeAway writes the file anew without the name of the computer. "ssh-keygen -R" would take the other computers of its
// lines too, and leave a copy of the file.
func (e *errand) takeAway(stopping context.Context, path string) error {
	about, err := os.Stat(path)
	if err != nil {
		return err
	}
	was, err := os.ReadFile(path)
	if err != nil {
		return err
	}
	found, err := e.entries(stopping, path)
	if err != nil {
		return err
	}
	var numbers []int
	for _, one := range marked(found, "") {
		numbers = append(numbers, one.line)
	}
	if now, err := os.ReadFile(path); err != nil || !bytes.Equal(now, was) {
		return errors.Join(errors.New(path+" has changed meanwhile"), err)
	}
	return whole.Write(path, without(was, numbers, e.to.keptAs()), about.Mode().Perm())
}

// without returns the lines of a file of fingerprints, where those with these numbers, counted from 1, no longer stand
// for the computer of this name. They stay for others.
func without(data []byte, numbers []int, name string) []byte {
	var kept []string
	for n, line := range strings.SplitAfter(string(data), "\n") {
		if !slices.Contains(numbers, n+1) {
			kept = append(kept, line)
			continue
		}
		line = strings.TrimLeft(line, " \t")
		// The names end at a blank or a tab.
		end := strings.IndexAny(line, " \t")
		first, rest := line[:end], line[end:]
		// A name that is hashed has a line of its own.
		others := slices.DeleteFunc(strings.Split(first, ","), func(one string) bool {
			return strings.EqualFold(one, name) || strings.HasPrefix(one, "|")
		})
		if len(others) == 0 {
			continue
		}
		if strings.ContainsAny(strings.Join(others, ""), "*?") {
			// So that a pattern does not stand for it either.
			others = append([]string{"!" + name}, others...)
		}
		kept = append(kept, strings.Join(others, ",")+rest)
	}
	return []byte(strings.Join(kept, ""))
}

func writable(path string) bool {
	const write = 2
	return syscall.Access(path, write) == nil && syscall.Access(filepath.Dir(path), write) == nil
}

// leadsNowhere returns whether a path is a link to one in a folder that is missing. Such a folder is not made, as it
// can be on a drive that is not there now.
func leadsNowhere(path string) bool {
	led := false
	for range 40 {
		to, err := os.Readlink(path)
		if err != nil {
			break
		}
		if !filepath.IsAbs(to) {
			to = filepath.Join(filepath.Dir(path), to)
		}
		path, led = to, true
	}
	_, err := os.Stat(filepath.Dir(path))
	return led && errors.Is(err, os.ErrNotExist)
}

// addLine puts a line at the end of a file of the person's, which can be missing, or lack the end of its last line.
func addLine(path string, line []byte) error {
	if err := os.MkdirAll(filepath.Dir(path), 0o700); err != nil {
		return err
	}
	file, err := os.OpenFile(path, os.O_RDWR|os.O_APPEND|os.O_CREATE, 0o600)
	if err != nil {
		return err
	}
	defer file.Close()
	about, err := file.Stat()
	if err != nil {
		return err
	}
	if !about.Mode().IsRegular() {
		return errors.New(path + " is no file")
	}
	last := []byte{'\n'}
	if about.Size() > 0 {
		if _, err := file.ReadAt(last, about.Size()-1); err != nil {
			return err
		}
	}
	if last[0] != '\n' {
		line = append([]byte{'\n'}, line...)
	}
	if _, err := file.Write(line); err != nil {
		return err
	}
	return file.Sync()
}
