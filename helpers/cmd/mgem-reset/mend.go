// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"slices"
	"strings"
)

// cutRun returns what the record of a run says that has not come to its end, and whether it is one. A record without
// items, or with a name that is none of ours, is not taken for one.
func (h homes) cutRun(name string) (past, bool) {
	one, known := h.read(name)
	places := h.places()
	return one, known && len(one.Items) > 0 && isFolder(filepath.Join(h.aside(), name, comingName)) &&
		!slices.ContainsFunc(one.Items, func(i item) bool { _, ours := places[i.Name]; return !ours })
}

// cutOff returns the newest run that has not come to its end, if there is one.
func (h homes) cutOff() (past, bool) {
	for _, name := range h.folders() {
		if one, cut := h.cutRun(name); cut {
			return one, true
		}
	}
	return past{}, false
}

// mend takes back every run that was cut off, so that all is as it was before it. It returns whether that was
// possible for the newest. Where the person has changed one of the files since, nothing of that run is moved, and it
// counts as done: what it has put aside can then be had back by an undo, as of any other.
func (h homes) mend() (bool, error) {
	newest, some := h.cutOff()
	taken := false
	var copies []string
	for _, name := range h.folders() {
		folder := filepath.Join(h.aside(), name)
		if !isFolder(filepath.Join(folder, comingName)) {
			continue
		}
		one, cut := h.cutRun(name)
		if !cut {
			// Cut off before anything was moved, or not ours: only what is empty goes, and the rest does not matter.
			finish(folder)
			continue
		}
		done, err := h.takeBack(one)
		if err != nil {
			return false, fmt.Errorf("what was cut off on %s cannot be taken back, and is in %s: %w",
				one.moment(), h.shown(folder), h.withCopies(name, err))
		}
		if some && name == newest.name {
			taken = done
		}
		copies = append(copies, h.copies(name)...)
	}
	if len(copies) > 0 {
		return false, fmt.Errorf("what was cut off is put right, but for this, which is like nothing else and may not be "+
			"whole:\n%s\nLook at it, and move it to its place if it is wanted. The same command again goes on without it",
			strings.Join(copies, "\n"))
	}
	return taken, nil
}

// takeBack does that for one run.
func (h homes) takeBack(one past) (bool, error) {
	folder, places := filepath.Join(h.aside(), one.name), h.places()
	for _, i := range one.Items {
		// It can be on its way between any two of these.
		names := []string{
			places[i.Name].path, filepath.Join(folder, i.Name), filepath.Join(folder, comingName, i.Name), h.source(one, i),
		}
		for _, name := range names {
			if err := spare(partOf(name), folder, names...); err != nil {
				return false, err
			}
		}
	}
	steps, possible := h.stepsBack(one)
	for _, step := range steps {
		between()
		if err := step(); err != nil {
			return false, err
		}
	}
	for _, i := range one.Items {
		path, coming, source := places[i.Name].path, filepath.Join(folder, comingName, i.Name), h.source(one, i)
		var err error
		if isFolder(coming) && !there(source) {
			err = move(coming, source)
		} else if one.Of != "" {
			err = spare(coming, folder, source, path)
		} else {
			// MGEM has written it, from what was there.
			os.Remove(coming)
		}
		if err = errors.Join(err, ignoreMissing(settle(filepath.Dir(path)))); err != nil {
			return false, err
		}
	}
	between()
	return possible, finish(folder)
}

// source returns where an undo has taken this from.
func (h homes) source(one past, i item) string {
	of := one.Of
	if !folderForm.MatchString(of) {
		// Not a name of ours. It stays with its own run.
		of = one.name
	}
	return filepath.Join(h.aside(), of, i.Name)
}

// stepsBack returns what is to be done to take back a run that was cut off, or that this is not possible without
// losing something. An item can be in its place, or put aside, or put aside with the other in its place.
func (h homes) stepsBack(one past) (steps []func() error, possible bool) {
	places, folder := h.places(), filepath.Join(h.aside(), one.name)
	var touched []change
	for _, i := range slices.Backward(one.Items) {
		p := places[i.Name]
		kept := filepath.Join(folder, i.Name)
		coming, source := filepath.Join(folder, comingName, i.Name), h.source(one, i)
		came := i.Came != "" && fingerprint(p.path) == i.Came
		away := func() error { return os.Remove(p.path) }
		if came && isFolder(p.path) {
			// On its way to another drive, or back, it can be in both places.
			away = func() error { return move(p.path, source) }
			for _, other := range []string{coming, source} {
				if there(other) {
					came, away = alike(p.path, other), func() error { return spare(p.path, folder, other) }
					break
				}
			}
		}
		switch {
		case !there(kept) && (i.Had || !there(p.path)):
			// Nothing was moved yet.
			continue
		case !there(kept) && came:
			steps = append(steps, away)
		case !there(kept):
			// It was made since.
			if !there(coming) && !p.made {
				return nil, false
			}
			continue
		case !there(p.path):
			steps = append(steps, func() error { return move(kept, p.path) })
		case alike(kept, p.path):
			steps = append(steps, func() error { return spare(kept, folder, p.path) })
		case came && !isFolder(kept) && !isFolder(p.path):
			steps = append(steps, func() error { return move(kept, p.path) })
		case came:
			steps = append(steps, away, func() error { return move(kept, p.path) })
		case p.made:
			// mgem-shell has made it again, from the others.
			continue
		default:
			return nil, false
		}
		touched = append(touched, change{name: i.Name})
	}
	if h.behindLink(touched) != nil {
		return nil, false
	}
	return steps, true
}
