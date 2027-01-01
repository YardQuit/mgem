// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"encoding/json"
	"errors"
	"fmt"
	"io/fs"
	"os"
	"path/filepath"
	"sync"
	"time"
	"unicode/utf8"

	"mgem/helpers/internal/whole"
)

// places knows where the person was last with each program, in a file.
type places struct {
	path string
	lock sync.Mutex
}

// place is where the person was and how large the window was.
type place struct {
	Folder string    `json:"folder"`
	Size   []int     `json:"size"`
	Last   time.Time `json:"last"`
}

const (
	// mostPlaces is how many programs are kept. The ones that asked longest ago are forgotten.
	mostPlaces = 100
	// longestFile is how large the file may be: paths are at most 4 kB long.
	longestFile = 1 << 20
	// patience is how long is waited for a drive to say whether a folder is there.
	patience = time.Second
	// mostLooks is how many looks at folders can be under way. Each that waits for a drive holds a thread.
	mostLooks = 16
)

// looks has one for each look that is under way.
var looks = make(chan struct{}, mostLooks)

// placesFile returns where the file is, or nothing where there is no home folder.
func placesFile() string {
	state := os.Getenv("XDG_STATE_HOME")
	if !filepath.IsAbs(state) {
		home, err := os.UserHomeDir()
		if err != nil {
			return ""
		}
		state = filepath.Join(home, ".local", "state")
	}
	return filepath.Join(state, "mgem", "chosen-folders.json")
}

func (p *places) read() map[string]place {
	known := map[string]place{}
	text, err := whole.Read(p.path, longestFile)
	if err == nil {
		err = json.Unmarshal(text, &known)
	}
	if known == nil {
		// The file says "null".
		known = map[string]place{}
	}
	if err != nil && !errors.Is(err, fs.ErrNotExist) {
		fmt.Fprintln(os.Stderr, "the folders of last time:", err)
		return map[string]place{}
	}
	return known
}

// begin fills in the folder and the size that the window begins with: the folder that the program wants, or else
// the one of last time, or none, which is the home folder.
func (p *places) begin(a *asked) {
	p.lock.Lock()
	last := p.read()[a.wish.Asker]
	p.lock.Unlock()
	if len(last.Size) == 2 {
		a.wish.Size = last.Size
	}
	if !isFolder(a.wish.Folder) {
		a.wish.Folder = ""
		if isFolder(last.Folder) {
			a.wish.Folder = last.Folder
		}
	}
}

// keep notes where the person was with a program.
func (p *places) keep(id string, given answer) {
	p.lock.Lock()
	defer p.lock.Unlock()
	known := p.read()
	known[id] = place{Folder: given.Folder, Size: given.Size, Last: time.Now()}
	for len(known) > mostPlaces {
		oldest := id
		for other, one := range known {
			if one.Last.Before(known[oldest].Last) {
				oldest = other
			}
		}
		delete(known, oldest)
	}
	text, err := json.Marshal(known)
	if err == nil {
		err = os.MkdirAll(filepath.Dir(p.path), 0o700)
	}
	if err == nil {
		err = whole.Write(p.path, text, 0o600)
	}
	if err != nil {
		fmt.Fprintln(os.Stderr, "the folder is not kept:", err)
	}
}

// isFolder reports whether there is a folder at a path that the window can show. One on a drive that does not
// answer in time counts, as the window says what is the matter with it. So does any while too many do not answer.
func isFolder(path string) bool {
	if !filepath.IsAbs(path) || !utf8.ValidString(path) {
		return false
	}
	select {
	case looks <- struct{}{}:
	default:
		return true
	}
	found := make(chan bool, 1)
	go func() {
		defer func() { <-looks }()
		about, err := os.Stat(path)
		found <- err == nil && about.IsDir() || errors.Is(err, fs.ErrPermission)
	}()
	select {
	case is := <-found:
		return is
	case <-time.After(patience):
		return true
	}
}
