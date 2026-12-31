// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"bytes"
	"crypto/sha256"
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
// The next run takes that one back first: see mend.
//
// The places and these folders can be on two drives, which write in an order of their own. A power cut can then undo
// a step on the one and not a later step on the other. So nothing is deleted, or replaced, on one drive before what
// takes over from it is on the other one's disk under its last name:
//
//	prepare      The record and the copies of what is to come are on the disk. The places are as they were.
//	keep, bring  A second one of what was there is on the disk, by its own name. The place still has the first.
//	move         The first is deleted, or what is to come replaces it. The place has either, and the first is kept.
//	             What has come is on the disk before it goes from .coming.
//	put          All places are on the disk. Only then .coming goes, and the run is done.
//
// An undo is the same with an earlier folder as where things come from. Its files are copied, so they stay there too.
// A folder is moved: it is in the earlier folder, then in .coming, then in its place, and bring has the next one on
// the disk before the last one goes. To take back a run goes by move as well, and .coming goes last.
// On one drive the names change in the order in which this is done.
const (
	recordName = ".record.json"
	comingName = ".coming"
	lockName   = ".lock"
	// partMark begins the name of what is not whole or not wanted, and copyMark that of a copy that is like nothing else.
	partMark = ".mgem-reset-"
	copyMark = "copy-"
)

// record says what was done.
type record struct {
	// Doing is "reset" or "undo".
	Doing string `json:"doing"`
	// Parts are those that were asked for.
	Parts []string `json:"parts"`
	// Of is the name of the folder that an undo takes from.
	Of    string `json:"of,omitempty"`
	Items []item `json:"items"`
}

// item is a place, by its name in homes.places.
type item struct {
	Name string `json:"name"`
	// Had says whether something was there.
	Had bool `json:"had"`
	// Came is the fingerprint of what was to come in its place, or empty.
	Came string `json:"came,omitempty"`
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
	return name, h.withCopies(name, h.fill(name, doing, asked, changes))
}

// fill makes the changes, with the folder of this name for what was there.
func (h homes) fill(name, doing string, asked []string, changes []change) error {
	folder := filepath.Join(h.aside(), name)
	if err := h.prepare(folder, record{Doing: doing, Parts: asked}, changes); err != nil {
		h.clear(folder, changes)
		return unchanged(err)
	}
	places := h.places()
	for at, c := range changes {
		err := swap(places[c.name].path, folder, c)
		if err == nil {
			continue
		}
		var stuck error
		for _, done := range slices.Backward(changes[:at+1]) {
			stuck = errors.Join(stuck, swapBack(places[done.name].path, folder, done))
		}
		if stuck != nil {
			return fmt.Errorf("%w. Not all of it could be put back (%w): what is missing is in %s", err, stuck, h.shown(folder))
		}
		h.clear(folder, changes)
		return unchanged(err)
	}
	between()
	// This marks it as done, and takes no room on the disk.
	os.Remove(filepath.Join(folder, comingName))
	return nil
}

// prepare writes the record and all that is to come. The record is first: a folder that comes back is moved, not
// copied, and has to be found again after a cut.
func (h homes) prepare(folder string, r record, changes []change) error {
	coming := filepath.Join(folder, comingName)
	if err := os.Mkdir(coming, 0o700); err != nil {
		return err
	}
	places := h.places()
	for _, c := range changes {
		came := ""
		if c.text != nil {
			came = fingerprintOf(c.text)
		} else if c.from != "" {
			came, r.Of = fingerprint(c.from), filepath.Base(filepath.Dir(c.from))
		}
		r.Items = append(r.Items, item{Name: c.name, Had: c.had, Came: came})
	}
	text, err := json.MarshalIndent(r, "", "    ")
	if err == nil {
		err = writeNew(filepath.Join(folder, recordName), append(text, '\n'), 0o600)
	}
	if err = errors.Join(err, settle(folder), settle(h.aside())); err != nil {
		return err
	}
	for _, c := range changes {
		path := places[c.name].path
		if err := spare(partOf(path), folder, path, c.from); err != nil {
			return err
		}
		between()
		var err error
		if isFolder(c.from) {
			err = os.Rename(c.from, filepath.Join(coming, c.name))
		} else if c.from != "" {
			err = copyOf(c.from, filepath.Join(coming, c.name))
		} else if c.text != nil {
			mode := fs.FileMode(0o644)
			if facts, err := os.Stat(path); err == nil {
				mode = facts.Mode().Perm()
			}
			err = writeNew(filepath.Join(coming, c.name), c.text, mode)
		}
		if err != nil {
			return err
		}
	}
	return settle(coming)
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
	finish(folder)
}

// finish marks the run of a folder as done, if nothing is to come any more, and deletes the folder if the run has put
// nothing aside.
func finish(folder string) error {
	if err := os.Remove(filepath.Join(folder, comingName)); err != nil {
		return err
	}
	if entries, err := os.ReadDir(folder); err == nil && len(entries) == 1 {
		os.Remove(filepath.Join(folder, recordName))
	}
	os.Remove(folder)
	return nil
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
			return err
		}
	}
	if c.comes() {
		between()
		if err := makeFolder(filepath.Dir(path)); err != nil {
			return err
		}
		if err := move(coming, path); err != nil {
			return err
		}
	} else if !c.had {
		return nil
	}
	return settle(filepath.Dir(path))
}

// makeFolder makes a folder and those that it is in, down to the disk.
func makeFolder(path string) error {
	if facts, err := os.Stat(path); err == nil && facts.IsDir() {
		return nil
	}
	if err := makeFolder(filepath.Dir(path)); err != nil {
		return err
	}
	if err := os.Mkdir(path, 0o755); err != nil {
		return err
	}
	return settle(filepath.Dir(path))
}

// swapBack undoes swap, also one that has done only a part of it.
func swapBack(path, folder string, c change) error {
	kept, coming := filepath.Join(folder, c.name), filepath.Join(folder, comingName, c.name)
	switch arrived := c.comes() && !there(coming); {
	case !arrived && alike(kept, path):
		// It has not left its place.
		return spare(kept, folder, path)
	case !arrived && !c.had && alike(coming, path):
		// It has come, but could not be deleted from where it waited.
		return spare(path, folder, coming)
	case arrived && (!there(kept) || isFolder(kept) || isFolder(path)):
		// A file goes over it below. Anything else has to make way first.
		if err := move(path, coming); err != nil {
			return err
		}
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
// another drive it goes by a copy.
func move(from, to string) error {
	err := os.Rename(from, to)
	if !errors.Is(err, syscall.EXDEV) {
		return err
	}
	if err := bring(from, to); err != nil {
		return err
	}
	between()
	if !isFolder(from) {
		return os.Remove(from)
	}
	if err := discard(from); err != nil {
		deleteAll(to)
		return err
	}
	return nil
}

// discard deletes what there is a copy of. It is out of its place in one step, and at no moment there in part.
func discard(path string) error {
	if part := partOf(path); part != path {
		if err := os.Rename(path, part); err != nil {
			return err
		}
		between()
	}
	deleteAll(partOf(path))
	return nil
}

// deleteAll deletes what is at a path. A folder in it that nobody may write to would stay, and be in the way later, so
// the person's own get that right first. What a link leads to is not touched.
func deleteAll(path string) {
	filepath.WalkDir(path, func(inside string, entry fs.DirEntry, err error) error {
		if err == nil && entry.IsDir() {
			os.Chmod(inside, 0o700)
		}
		return nil
	})
	os.RemoveAll(path)
}

// partOf returns the name beside a path for a copy that is not whole, or that is no longer wanted.
func partOf(path string) string {
	return filepath.Join(filepath.Dir(path), partMark+strings.TrimPrefix(filepath.Base(path), partMark))
}

// bring makes a copy that has its name only once it is whole. Without an error the copy is on the disk by that name,
// so that the first one may go. With one there is no copy.
func bring(from, to string) error {
	part := partOf(to)
	if there(part) {
		return fmt.Errorf("%s is in the way", part)
	}
	err := copyOf(from, part)
	if err == nil {
		err = os.Rename(part, to)
	}
	if err != nil {
		deleteAll(part)
		return err
	}
	if err = settle(filepath.Dir(to)); err != nil {
		deleteAll(to)
	}
	return err
}

// copyOf makes a copy of a file with its times and rights, of a link as a link, or of a folder with all in it.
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
	if facts.IsDir() {
		return copyOfFolder(from, to, facts)
	}
	if !facts.Mode().IsRegular() {
		return fmt.Errorf("%s is neither a file, a link nor a folder, and cannot go to another drive", from)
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

func copyOfFolder(from, to string, facts fs.FileInfo) error {
	entries, err := os.ReadDir(from)
	if err == nil {
		err = os.Mkdir(to, 0o700)
	}
	if err != nil {
		return err
	}
	for _, entry := range entries {
		if err := copyOf(filepath.Join(from, entry.Name()), filepath.Join(to, entry.Name())); err != nil {
			return err
		}
	}
	return errors.Join(settle(to), os.Chmod(to, facts.Mode().Perm()), os.Chtimes(to, facts.ModTime(), facts.ModTime()))
}

// alike says whether the same is at two paths: a file, a link, or a folder with all in it.
func alike(one, other string) bool { return within(one, other) && within(other, one) }

// within says whether all that is at a path is at another too. A file can be the beginning of the other one, and a
// folder can have less in it, as a copy that was cut off. What cannot be read is not.
func within(copy, whole string) bool {
	one, err := os.Lstat(copy)
	other, missing := os.Lstat(whole)
	if err != nil || missing != nil || one.Mode().Type() != other.Mode().Type() {
		return false
	}
	switch {
	case one.Mode()&fs.ModeSymlink != 0:
		target, err := os.Readlink(copy)
		same, missing := os.Readlink(whole)
		return err == nil && missing == nil && target == same
	case one.IsDir():
		entries, err := os.ReadDir(copy)
		return err == nil && !slices.ContainsFunc(entries, func(entry fs.DirEntry) bool {
			return !within(filepath.Join(copy, entry.Name()), filepath.Join(whole, entry.Name()))
		})
	case one.Mode().IsRegular():
		return begins(whole, copy)
	}
	return false
}

// begins says whether a file, however large, begins with all that is in another.
func begins(whole, start string) bool {
	long, err := os.Open(whole)
	if err != nil {
		return false
	}
	defer long.Close()
	short, err := os.Open(start)
	if err != nil {
		return false
	}
	defer short.Close()
	some, other := make([]byte, 1<<16), make([]byte, 1<<16)
	for {
		count, err := io.ReadFull(short, some)
		if _, missing := io.ReadFull(long, other[:count]); missing != nil || !bytes.Equal(some[:count], other[:count]) {
			return false
		}
		if err != nil {
			return err == io.EOF || err == io.ErrUnexpectedEOF
		}
	}
}

// spare deletes a copy, whole or not, if all of it is at one of the other paths too. Else it stays, with a name of its
// own in the folder of a run, of which copies tells. Nothing else here deletes a copy that this run has not just made.
func spare(copy, folder string, others ...string) error {
	if !there(copy) {
		return nil
	}
	between()
	for _, other := range others {
		if other != copy && within(copy, other) {
			if err := settle(filepath.Dir(other)); err != nil {
				return err
			}
			return discard(copy)
		}
	}
	name := strings.TrimPrefix(filepath.Base(copy), partMark)
	for number := 1; ; number++ {
		if to := filepath.Join(folder, fmt.Sprintf("%s%d-%s", copyMark, number, name)); !there(to) {
			return move(copy, to)
		}
	}
}

// copies returns the copies in the folder of a run that are like nothing else, for the person to look at.
func (h homes) copies(run string) (shown []string) {
	found, _ := filepath.Glob(filepath.Join(h.aside(), run, copyMark+"*"))
	for _, path := range found {
		shown = append(shown, h.shown(path))
	}
	return shown
}

// withCopies adds to an error where the copies in the folder of that run are.
func (h homes) withCopies(run string, err error) error {
	if found := h.copies(run); err != nil && len(found) > 0 {
		return fmt.Errorf("%w\n%s:\n%s", err, foundCopies, strings.Join(found, "\n"))
	}
	return err
}

// fingerprint returns what tells a file by what is in it, or a link by where it leads. Folders are all alike.
func fingerprint(path string) string {
	facts, err := os.Lstat(path)
	if err != nil {
		return ""
	}
	if facts.IsDir() {
		return "folder"
	}
	if target, err := os.Readlink(path); err == nil {
		return "link to " + target
	}
	text, err := readFile(path)
	if err != nil {
		return ""
	}
	return fingerprintOf(text)
}

func fingerprintOf(text []byte) string { return fmt.Sprintf("%x", sha256.Sum256(text)) }

// writeNew writes a file that is not there yet, down to the disk.
func writeNew(path string, text []byte, mode fs.FileMode) error {
	out, err := os.OpenFile(path, os.O_WRONLY|os.O_CREATE|os.O_EXCL, 0o600)
	if err != nil {
		return err
	}
	_, err = out.Write(text)
	return errors.Join(err, out.Chmod(mode), out.Sync(), out.Close())
}

// flush has what is written to a file or folder brought to the disk. The tests look at when that is.
var flush = (*os.File).Sync

// settle has a folder's names written to the disk. Some network drives cannot be asked for that.
func settle(folder string) error {
	open, err := os.Open(folder)
	if err != nil {
		return err
	}
	defer open.Close()
	if err := flush(open); !errors.Is(err, syscall.EINVAL) && !errors.Is(err, errors.ErrUnsupported) {
		return err
	}
	return nil
}

// past is one of the folders, as it can be taken back.
type past struct {
	name string
	record
	// back are the changes that take it back.
	back []change
}

// pasts returns those that can be taken back, the newest first, without what was cut off.
func (h homes) pasts() []past {
	places, running := h.places(), h.shellRuns()
	var all []past
	for _, name := range h.folders() {
		folder := filepath.Join(h.aside(), name)
		one, known := h.read(name)
		if !known || there(filepath.Join(folder, comingName)) {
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

// read returns what the record of a folder says, and whether there is one.
func (h homes) read(name string) (past, bool) {
	one := past{name: name}
	text, err := readFile(filepath.Join(h.aside(), name, recordName))
	return one, err == nil && json.Unmarshal(text, &one.record) == nil
}
