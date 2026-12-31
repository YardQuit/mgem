// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"errors"
	"fmt"
	"io/fs"
	"os"
	"path/filepath"
	"syscall"
	"time"

	"mgem/helpers/internal/whole"
)

// private is the mode of a picture: the screen can have anything on it.
const private = 0o600

// saveNew writes a picture into a folder, which is made when it is missing, under a name with the
// time that no file there has. It returns its path.
func saveNew(folder string, picture []byte, now time.Time) (string, error) {
	if !filepath.IsAbs(folder) {
		return "", fmt.Errorf("%q is no whole path of a folder", folder)
	}
	// A link to a folder is a folder. One that leads nowhere is not filled in.
	if err := os.MkdirAll(folder, 0o700); err != nil {
		return "", reason(folder, err)
	}
	path, err := whole.Add(func(n int) string {
		name := now.Format("screenshot_2006-01-02_15-04-05")
		if n > 1 {
			name += fmt.Sprintf("_%d", n)
		}
		return filepath.Join(folder, name+".png")
	}, picture, private)
	if err != nil {
		return "", reason(folder, err)
	}
	return path, nil
}

// saveOver writes a picture in the place of the one at path, and returns where that is. What a link
// points to is replaced, not the link: what was covered up in the new picture is not to stay in the old.
func saveOver(path string, picture []byte) (string, error) {
	real, err := filepath.EvalSymlinks(path)
	if err != nil {
		return "", reason(path, err)
	}
	if facts, err := os.Lstat(real); err != nil || !facts.Mode().IsRegular() {
		return "", fmt.Errorf("%s is no file", path)
	}
	if err := whole.Write(real, picture, private); err != nil {
		return "", reason(real, err)
	}
	return real, nil
}

// reason puts an error about a place into words for the person.
func reason(place string, err error) error {
	switch {
	case errors.Is(err, syscall.ENOSPC), errors.Is(err, syscall.EDQUOT):
		return fmt.Errorf("there is no room left on the disk for %s", place)
	case errors.Is(err, fs.ErrPermission), errors.Is(err, syscall.EROFS):
		return fmt.Errorf("%s cannot be written to", place)
	case errors.Is(err, syscall.ENOTDIR), errors.Is(err, fs.ErrExist):
		return fmt.Errorf("%s is no folder", place)
	}
	return err
}
