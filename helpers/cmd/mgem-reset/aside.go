// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"io/fs"
	"os"
	"path/filepath"
	"regexp"
	"slices"
	"strconv"
	"strings"
	"syscall"
	"time"
)

// What is put aside goes into a folder of its own for each time, named by the date. In it are
//
//	settings.json and others   as they were
//	.record.json               what was done
//	.coming                    what is to come in their place, until all is done
//
// All that is to come is written before anything is moved, so a full disk stops it while nothing
// has changed. Then each place has at any moment either what it had or what it is to have. A
// folder that still has .coming is of a run that was cut off, and what was moved until then is in it.
const (
	recordName = ".record.json"
	comingName = ".coming"
	lockName   = ".lock"
)

// record says what was done.
type record struct {
	// Doing is "reset" or "undo".
	Doing string `json:"doing"`
	// Parts are those that were asked for.
	Parts []string `json:"parts"`
	Items []item   `json:"items"`
}

// item is a place, by its name in homes.places.
type item struct {
	Name string `json:"name"`
	// Had says whether something was there.
	Had bool `json:"had"`
}

func (h homes) aside() string { return filepath.Join(h.state, "reset") }

// lock keeps a second run away until the function that it returns is called.
func (h homes) lock() (func(), error) {
	if err := os.MkdirAll(h.aside(), 0o700); err != nil {
		return nil, unchanged(err)
	}
	file, err := os.OpenFile(filepath.Join(h.aside(), lockName), os.O_RDWR|os.O_CREATE|syscall.O_NOFOLLOW, 0o600)
	if err != nil {
		return nil, unchanged(err)
	}
	if err := syscall.Flock(int(file.Fd()), syscall.LOCK_EX|syscall.LOCK_NB); err != nil {
		file.Close()
		return nil, errors.New("this is being done already; nothing was changed here")
	}
	return func() { file.Close() }, nil
}

// unchanged words a fault that came before anything was changed.
func unchanged(err error) error {
	if errors.Is(err, syscall.ENOSPC) || errors.Is(err, syscall.EDQUOT) {
		return fmt.Errorf("the disk is full, so nothing was changed. Make some room first (%w)", err)
	}
	return fmt.Errorf("nothing was changed: %w", err)
}

// newFolder makes the folder for this time. Its name comes after all others, also when the
// clock has been set back.
func (h homes) newFolder(now time.Time) (string, error) {
	name := now.Format("2006-01-02_150405")
	if all := h.folders(); len(all) > 0 && all[0] >= name {
		moment, number, _ := strings.Cut(all[0], "+")
		count, _ := strconv.Atoi(number)
		name = fmt.Sprintf("%s+%03d", moment, count+1)
	}
	return name, os.Mkdir(filepath.Join(h.aside(), name), 0o700)
}

var folderForm = regexp.MustCompile(`^\d{4}-\d\d-\d\d_\d{6}(\+\d{3,})?$`)

// folders returns the names of those that there are, the newest first.
func (h homes) folders() []string {
	entries, _ := os.ReadDir(h.aside())
	var names []string
	for _, entry := range entries {
		if entry.IsDir() && folderForm.MatchString(entry.Name()) {
			names = append(names, entry.Name())
		}
	}
	slices.Sort(names)
	slices.Reverse(names)
	return names
}

// between is called before each step that moves or copies something. The tests cut a run off with it.
var between = func() {}

// put makes the changes and keeps what was there in a new folder, whose name it returns. With an
// error everything is again as it was, unless the error says otherwise.
func (h homes) put(doing string, asked []string, changes []change, now time.Time) (string, error) {
	name, err := h.newFolder(now)
	if err != nil {
		return "", unchanged(err)
	}
	folder := filepath.Join(h.aside(), name)
	if err := h.prepare(folder, record{Doing: doing, Parts: asked}, changes); err != nil {
		h.clear(folder, changes)
		return "", unchanged(err)
	}
	places := h.places()
	for at, c := range changes {
		if err = swap(places[c.name].path, folder, c); err == nil {
			continue
		}
		var stuck error
		for _, done := range slices.Backward(changes[:at+1]) {
			stuck = errors.Join(stuck, swapBack(places[done.name].path, folder, done))
		}
		if stuck != nil {
			return "", fmt.Errorf("%w. Not all of it could be put back (%w): what is missing is in %s", err, stuck, h.shown(folder))
		}
		h.clear(folder, changes)
		return "", unchanged(err)
	}
	between()
	// This marks it as done, and takes no room on the disk.
	os.Remove(filepath.Join(folder, comingName))
	return name, nil
}

// prepare writes the record and all that is to come.
func (h homes) prepare(folder string, r record, changes []change) error {
	coming := filepath.Join(folder, comingName)
	if err := os.Mkdir(coming, 0o700); err != nil {
		return err
	}
	places := h.places()
	for _, c := range changes {
		r.Items = append(r.Items, item{Name: c.name, Had: c.had})
		var err error
		if isFolder(c.from) {
			err = os.Rename(c.from, filepath.Join(coming, c.name))
		} else if c.from != "" {
			err = copyOf(c.from, filepath.Join(coming, c.name))
		} else if c.text != nil {
			mode := fs.FileMode(0o644)
			if facts, err := os.Stat(places[c.name].path); err == nil {
				mode = facts.Mode().Perm()
			}
			err = writeNew(filepath.Join(coming, c.name), c.text, mode)
		}
		if err != nil {
			return err
		}
	}
	text, err := json.MarshalIndent(r, "", "    ")
	if err == nil {
		err = writeNew(filepath.Join(folder, recordName), append(text, '\n'), 0o600)
	}
	if err != nil {
		return err
	}
	return errors.Join(settle(coming), settle(folder), settle(h.aside()))
}

// clear takes away what prepare has made. Whatever else is in the folder stays, and so does the
// folder then.
func (h homes) clear(folder string, changes []change) {
	for _, c := range changes {
		if coming := filepath.Join(folder, comingName, c.name); isFolder(coming) {
			os.Rename(coming, c.from)
		} else {
			os.Remove(coming)
		}
	}
	os.Remove(filepath.Join(folder, comingName))
	if entries, err := os.ReadDir(folder); err == nil && len(entries) == 1 {
		os.Remove(filepath.Join(folder, recordName))
	}
	os.Remove(folder)
}

// swap puts aside what is at a path, and brings there what is to come. A file whose place another
// takes is replaced in one step, so that nobody finds it missing.
func swap(path, folder string, c change) error {
	kept, coming := filepath.Join(folder, c.name), filepath.Join(folder, comingName, c.name)
	if there(path) {
		between()
		var err error
		if c.comes() && !isFolder(path) && !isFolder(coming) {
			err = keep(path, kept)
		} else {
			err = move(path, kept)
		}
		if err != nil {
			// It is still in its place, and this is at most a copy.
			if !isFolder(kept) {
				os.Remove(kept)
			}
			return err
		}
	}
	if !c.comes() {
		return nil
	}
	between()
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		return err
	}
	return move(coming, path)
}

// swapBack undoes swap, also one that has done only a part of it.
func swapBack(path, folder string, c change) error {
	kept, coming := filepath.Join(folder, c.name), filepath.Join(folder, comingName, c.name)
	if c.comes() && !there(coming) {
		// A file goes over it below. Anything else has to make way first.
		if !there(kept) || isFolder(kept) || isFolder(path) {
			if err := move(path, coming); err != nil {
				return err
			}
		}
	} else if c.comes() && !isFolder(coming) && there(path) && !isFolder(kept) {
		// Its place was not given to another yet.
		return ignoreMissing(os.Remove(kept))
	}
	return ignoreMissing(move(kept, path))
}

func ignoreMissing(err error) error {
	if errors.Is(err, fs.ErrNotExist) {
		return nil
	}
	return err
}

func isFolder(path string) bool {
	facts, err := os.Lstat(path)
	return err == nil && facts.IsDir()
}

// keep gives a file or link a second name, or makes a copy of it where that cannot be.
func keep(from, to string) error {
	if os.Link(from, to) == nil {
		return nil
	}
	return bring(from, to)
}

// move brings a file, a link or a folder to another path. What is there gives way in one step. To
// another drive it goes by a copy; a folder does not go there.
func move(from, to string) error {
	err := os.Rename(from, to)
	if !errors.Is(err, syscall.EXDEV) {
		return err
	}
	if err := bring(from, to); err != nil {
		return err
	}
	return os.Remove(from)
}

// bring makes a copy that has its name only once it is whole.
func bring(from, to string) error {
	part := filepath.Join(filepath.Dir(to), ".mgem-reset-"+filepath.Base(to))
	// One of a run that was cut off.
	os.Remove(part)
	err := copyOf(from, part)
	if err == nil {
		err = os.Rename(part, to)
	}
	if err != nil {
		os.Remove(part)
	}
	return err
}

// copyOf makes a copy of a file with its times and rights, or of a link as a link.
func copyOf(from, to string) error {
	facts, err := os.Lstat(from)
	if err != nil {
		return err
	}
	if facts.Mode()&fs.ModeSymlink != 0 {
		target, err := os.Readlink(from)
		if err != nil {
			return err
		}
		return os.Symlink(target, to)
	}
	if !facts.Mode().IsRegular() {
		return fmt.Errorf("%s is neither a file nor a link, and cannot go to another drive", from)
	}
	in, err := os.Open(from)
	if err != nil {
		return err
	}
	defer in.Close()
	out, err := os.OpenFile(to, os.O_WRONLY|os.O_CREATE|os.O_EXCL, 0o600)
	if err != nil {
		return err
	}
	between()
	_, err = io.Copy(out, in)
	if err = errors.Join(err, out.Chmod(facts.Mode().Perm()), out.Sync(), out.Close()); err != nil {
		return err
	}
	return os.Chtimes(to, facts.ModTime(), facts.ModTime())
}

// writeNew writes a file that is not there yet, down to the disk.
func writeNew(path string, text []byte, mode fs.FileMode) error {
	out, err := os.OpenFile(path, os.O_WRONLY|os.O_CREATE|os.O_EXCL, 0o600)
	if err != nil {
		return err
	}
	_, err = out.Write(text)
	return errors.Join(err, out.Chmod(mode), out.Sync(), out.Close())
}

// settle has a folder's names written to the disk.
func settle(folder string) error {
	open, err := os.Open(folder)
	if err != nil {
		return err
	}
	defer open.Close()
	return open.Sync()
}

// past is one of the folders, as it can be taken back.
type past struct {
	name string
	record
	// finished says that it was not cut off.
	finished bool
	// back are the changes that take it back.
	back []change
}

// pasts returns those that can be taken back, the newest first. An undo that was cut off is left out: asking
// for it again starts from the same folder as before.
func (h homes) pasts() []past {
	places, running := h.places(), h.shellRuns()
	var all []past
	for _, name := range h.folders() {
		folder := filepath.Join(h.aside(), name)
		one := past{name: name, finished: !there(filepath.Join(folder, comingName))}
		text, err := readFile(filepath.Join(folder, recordName))
		if err != nil || json.Unmarshal(text, &one.record) != nil || !one.finished && one.Doing == "undo" {
			continue
		}
		for _, i := range one.Items {
			p, known := places[i.Name]
			kept := filepath.Join(folder, i.Name)
			// One that was there and is not in the folder was never moved, or has been put back since.
			if !known || p.made && running || i.Had && !there(kept) {
				continue
			}
			c := change{name: i.Name, had: there(p.path), says: "is moved away"}
			if there(kept) {
				c.from, c.says = kept, "comes back"
			}
			if c.had || c.comes() {
				one.back = append(one.back, c)
			}
		}
		if len(one.back) > 0 {
			all = append(all, one)
		}
	}
	return all
}
