// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"bytes"
	"encoding/json"
	"slices"

	"mgem/helpers/internal/shown"
)

const (
	// maxShows is how many notices the shell is told of at a time. More wait for the next time.
	maxShows = 10
	// maxHeadline is how much of an unread notice is in the menu of the bell.
	maxHeadline = 100
)

// screen has what the shell is to be told of the notices on the screen, by their numbers. However
// often one changes, and however many come and go, the shell hears of each as it is when it is
// told, and of only so many at a time.
type screen struct {
	// waiting has those to tell of, the oldest first, and coming which of them are to come on the
	// screen, and not only to change there.
	waiting []uint32
	coming  map[uint32]bool
	// there has those that were told of and have not gone since. The shell may have fewer.
	there map[uint32]bool
	gone  []uint32
}

func newScreen() screen { return screen{coming: map[uint32]bool{}, there: map[uint32]bool{}} }

// show has a notice told of. One that is not to come is only told of if it is there.
func (s *screen) show(id uint32, comes bool) {
	if !comes && !s.there[id] && !slices.Contains(s.waiting, id) {
		return
	}
	if !slices.Contains(s.waiting, id) {
		s.waiting = append(s.waiting, id)
	}
	s.coming[id] = s.coming[id] || comes
}

// drop has a notice taken away, or not told of at all.
func (s *screen) drop(id uint32) {
	s.waiting = slices.DeleteFunc(s.waiting, func(one uint32) bool { return one == id })
	delete(s.coming, id)
	if s.there[id] {
		delete(s.there, id)
		s.gone = append(s.gone, id)
	}
}

// next returns those to tell of now, each with whether it comes.
func (s *screen) next() ([]uint32, []bool) {
	now := s.waiting[:min(len(s.waiting), maxShows)]
	s.waiting = slices.Clone(s.waiting[len(now):])
	var comes []bool
	for _, id := range now {
		comes = append(comes, s.coming[id])
		s.there[id] = s.there[id] || s.coming[id]
		delete(s.coming, id)
	}
	return now, comes
}

// brief is what the menu of the bell has of a notice.
type brief struct {
	ID    uint32 `json:"id"`
	Rev   uint32 `json:"rev"`
	Time  int64  `json:"time"`
	App   string `json:"app"`
	Name  string `json:"name"`
	Title string `json:"title"`
}

func (n *notice) brief() brief {
	title := n.Title
	if title == "" {
		title = n.Text
	}
	return brief{n.ID, n.Rev, n.Time, n.App, n.Name, shown.Text(title, maxHeadline, 1)}
}

// seen returns the notice as the shell has it. What the program calls its actions is of no use there,
// but for the one that a click stands for.
func (n *notice) seen() notice {
	found := *n
	found.Sender, found.Actions = "", slices.Clone(n.Actions)
	for i := range found.Actions {
		if found.Actions[i].Key != defaultKey {
			found.Actions[i].Key = ""
		}
	}
	return found
}

// form returns something as a line of JSON, with no more signs than it takes.
func form(what any) ([]byte, error) {
	var line bytes.Buffer
	writer := json.NewEncoder(&line)
	writer.SetEscapeHTML(false)
	err := writer.Encode(what)
	return line.Bytes(), err
}
