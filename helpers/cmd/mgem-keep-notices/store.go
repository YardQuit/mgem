// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"cmp"
	"encoding/json"
	"errors"
	"io"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"syscall"
	"time"
)

// What is kept: for how long, how many, how many of one program, and about how many bytes.
const (
	maxAge     = 30 * 24 * time.Hour
	maxKept    = 500
	maxOfOne   = 100
	maxBytes   = 1 << 20
	maxPassing = 20
	// A file larger than this is none of ours.
	maxFile = 8 << 20
)

// errDamaged says nothing of what is in the file.
var errDamaged = errors.New("the notices that were kept cannot be read, and are begun anew")

// store has the notices, the newest first.
type store struct {
	path string
	list []*notice
	// last is the number that was given out last.
	last uint32
}

// kept is the form of the file.
type kept struct {
	// Bus is the id of the bus that the senders are on.
	Bus     string    `json:"bus"`
	Last    uint32    `json:"last"`
	Notices []*notice `json:"notices"`
}

// load reads the file. What is in it is checked as if it came from a program. The senders count
// only when they are on this bus. Without a file the list is empty, and so it is with an error.
func (s *store) load(bus string, now time.Time) error {
	s.list = nil
	file, err := os.OpenFile(s.path, os.O_RDONLY|syscall.O_NOFOLLOW|syscall.O_NONBLOCK, 0)
	if errors.Is(err, os.ErrNotExist) {
		return nil
	}
	if err != nil {
		return errDamaged
	}
	defer file.Close()
	if facts, err := file.Stat(); err != nil || !facts.Mode().IsRegular() {
		return errDamaged
	}
	data, err := io.ReadAll(io.LimitReader(file, maxFile+1))
	var found kept
	if err != nil || len(data) > maxFile || json.Unmarshal(data, &found) != nil {
		return errDamaged
	}
	s.last = found.Last
	seen := map[uint32]bool{0: true}
	for _, n := range found.Notices {
		if n == nil || seen[n.ID] {
			continue
		}
		seen[n.ID] = true
		n.check(now)
		n.Open = n.Open && found.Bus == bus
		if found.Bus != bus || n.Sender == "" {
			n.Sender, n.Actions = "", nil
		}
		s.list = append(s.list, n)
	}
	slices.SortStableFunc(s.list, func(a, b *notice) int { return cmp.Compare(b.Time, a.Time) })
	return nil
}

// check puts a notice from the file within the limits for one from a program.
func (n *notice) check(now time.Time) {
	// A name can be the id of an app, which is longer than the names that programs give.
	n.App, n.Name = clean(n.App, maxApp, 1), clean(n.Name, maxApp, 1)
	n.Title, n.Text = clean(n.Title, maxTitle, 1), clean(n.Text, maxText, maxLines)
	n.Time = min(n.Time, now.UnixMilli())
	n.Wait = min(max(n.Wait, 0), maxWait)
	if !iconName.MatchString(n.Icon) {
		n.Icon = ""
	}
	if !pictureName.MatchString(n.Picture) {
		n.Picture = ""
	}
	var pairs []string
	for _, one := range n.Actions {
		pairs = append(pairs, one.Key, one.Text)
	}
	n.Actions = actions(pairs)
}

// save writes the file whole or not at all. Nobody else can read it.
func (s *store) save(bus string) error {
	found := kept{Bus: bus, Last: s.last, Notices: []*notice{}}
	for _, n := range s.list {
		if !n.passing {
			found.Notices = append(found.Notices, n)
		}
	}
	data, err := form(found)
	if err != nil {
		return err
	}
	if err := os.MkdirAll(filepath.Dir(s.path), 0o700); err != nil {
		return err
	}
	return replace(s.path, data)
}

// replace puts a file with mode 600 in the place of the one at path, once all of it is on the
// disk.
func replace(path string, data []byte) error {
	// It is made anew with that mode, under a name that nobody else has.
	before, after := partOf(path)
	file, err := os.CreateTemp(filepath.Dir(path), before+"*"+after)
	if err != nil {
		return err
	}
	_, err = file.Write(data)
	if err == nil {
		err = file.Sync()
	}
	if closing := file.Close(); err == nil {
		err = closing
	}
	if err == nil {
		err = os.Rename(file.Name(), path)
	}
	if err != nil {
		os.Remove(file.Name())
	}
	return err
}

// partOf returns how the name of a file that is to take the place of the one at path begins and ends.
func partOf(path string) (string, string) { return "." + filepath.Base(path) + "-", ".part" }

// clearParts deletes what replace has left beside the file at path when it was cut off. Nobody else
// may be writing the file.
func clearParts(path string) {
	before, after := partOf(path)
	entries, _ := os.ReadDir(filepath.Dir(path))
	for _, entry := range entries {
		if name := entry.Name(); strings.HasPrefix(name, before) && strings.HasSuffix(name, after) {
			os.Remove(filepath.Join(filepath.Dir(path), name))
		}
	}
}

// find returns the notice with this number, or nil.
func (s *store) find(id uint32) *notice {
	if i := slices.IndexFunc(s.list, func(n *notice) bool { return n.ID == id }); i >= 0 {
		return s.list[i]
	}
	return nil
}

// free returns a number that no notice has.
func (s *store) free() uint32 {
	for {
		s.last++
		if s.last != 0 && s.find(s.last) == nil {
			return s.last
		}
	}
}

// add puts a notice first and returns those that have to go for it.
func (s *store) add(n *notice, now time.Time) []*notice {
	s.list = slices.Insert(s.list, 0, n)
	return s.shorten(now)
}

func (s *store) remove(n *notice) {
	s.list = slices.DeleteFunc(s.list, func(one *notice) bool { return one == n })
}

// shorten takes away the notices that are too old or too many, and returns them.
func (s *store) shorten(now time.Time) []*notice {
	var gone, left []*notice
	count, bytes, passing := 0, 0, 0
	of := map[string]int{}
	for _, n := range s.list {
		var stays bool
		if n.passing {
			passing++
			stays = passing <= maxPassing
		} else {
			count++
			bytes += n.size()
			of[n.program()]++
			stays = count <= maxKept && bytes <= maxBytes && of[n.program()] <= maxOfOne &&
				now.Sub(time.UnixMilli(n.Time)) <= maxAge
		}
		if stays {
			left = append(left, n)
		} else {
			gone = append(gone, n)
		}
	}
	s.list = left
	return gone
}
