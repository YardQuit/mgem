// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"context"
	"errors"
	"io/fs"
	"os"
	"path/filepath"
	"slices"
	"strings"

	"mgem/helpers/internal/whole"
)

// change is several changes to a home folder that are all made or all taken back.
type change struct {
	home     string
	stopping context.Context
	undo     []undoing
	// kept are the files that were there, beside their places until all is done.
	kept []*whole.Part
}

// undoing takes one step back. When that fails and the step has a file, the file is not as it was.
type undoing struct {
	file string
	back func() error
}

func (c *change) done(file string, back func() error) { c.undo = append(c.undo, undoing{file, back}) }

// readied is a file that is on the disk beside its place, with what puts back the one that is there now.
type readied struct {
	*change
	path string
	part *whole.Part
	back func() error
}

// ready writes a file beside its place, and a copy of the one that is there.
func (c *change) ready(p piece) (*readied, error) {
	part, err := c.beside("write", p)
	if err != nil {
		return nil, err
	}
	full := filepath.Join(c.home, p.path)
	back := func() error { return os.Remove(full) }
	if info, err := os.Lstat(full); err == nil {
		data, err := whole.Read(full, maxPiece)
		if err != nil {
			return nil, err
		}
		old, err := c.beside("keep", piece{p.path, data, info.Mode().Perm()})
		if err != nil {
			return nil, err
		}
		c.kept = append(c.kept, old)
		back = old.Place
	} else if !errors.Is(err, fs.ErrNotExist) {
		return nil, err
	}
	return &readied{c, p.path, part, back}, nil
}

func (c *change) beside(what string, p piece) (*whole.Part, error) {
	beforeStep(what + " " + p.path)
	if err := context.Cause(c.stopping); err != nil {
		return nil, err
	}
	part, err := whole.Beside(filepath.Join(c.home, p.path), p.data, p.mode)
	if err == nil {
		c.done("", func() error { part.Drop(); return nil })
	}
	return part, err
}

// place puts the file in its place.
func (r *readied) place() error {
	beforeStep("place " + r.path)
	if err := r.part.Place(); err != nil {
		return err
	}
	r.done("~/"+r.path, r.back)
	return nil
}

// end takes all steps back when there was an error, and returns what there is to tell of it.
func (c *change) end(err error) error {
	if err == nil {
		beforeStep("drop the old files")
		for _, old := range c.kept {
			old.Drop()
		}
		return nil
	}
	err = plain(err)
	var stuck []string
	for _, step := range slices.Backward(c.undo) {
		if step.back() != nil && step.file != "" {
			stuck = append(stuck, step.file)
		}
	}
	if len(stuck) > 0 {
		return &halfDone{err, stuck}
	}
	return err
}

// halfDone is an error after which these files could not be put back as they were.
type halfDone struct {
	error
	stuck []string
}

func (h *halfDone) Error() string {
	return h.error.Error() + ". These are not as they were, and could not be put back: " + strings.Join(h.stuck, ", ") +
		". Do the same again once that is mended"
}
