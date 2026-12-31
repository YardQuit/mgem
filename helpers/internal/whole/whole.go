// SPDX-License-Identifier: GPL-3.0-or-later

// Package whole writes files so that they are there whole or not at all.
package whole

import (
	"errors"
	"io/fs"
	"os"
	"path/filepath"
	"strconv"
)

// Write puts a file with this mode in the place of the one at path, once all of it is on the
// disk. A link there is replaced, and what it points to is left as it is.
func Write(path string, data []byte, mode fs.FileMode) error {
	part, err := beside(path, data, mode)
	if err != nil {
		return err
	}
	if err = os.Rename(part, path); err != nil {
		os.Remove(part)
	}
	return err
}

// Add puts a file with this mode under the first of the paths that name gives for 1, 2 and so on
// where there is nothing yet, once all of it is on the disk, and returns that path. All of them are
// in one folder.
func Add(name func(int) string, data []byte, mode fs.FileMode) (string, error) {
	part, err := beside(name(1), data, mode)
	if err != nil {
		return "", err
	}
	defer os.Remove(part)
	for n := 1; n <= mostNames; n++ {
		// Unlike a new name, a second one does not take the place of a file that is there.
		err = os.Link(part, name(n))
		if err != nil && !errors.Is(err, fs.ErrExist) {
			// The file system knows of no second names, such as that of most memory sticks.
			err = plainly(name(n), data, mode)
		}
		if err == nil || !errors.Is(err, fs.ErrExist) {
			return name(n), err
		}
	}
	return "", err
}

// mostNames is how many paths Add tries.
const mostNames = 1000

// plainly writes a file where there is none, and leaves nothing when that fails.
func plainly(path string, data []byte, mode fs.FileMode) error {
	file, err := os.OpenFile(path, os.O_WRONLY|os.O_CREATE|os.O_EXCL, mode)
	if err != nil {
		return err
	}
	return finish(file, data, mode)
}

// beside writes data to a file with a name that nobody else has, in the folder of path, and returns
// where that is.
func beside(path string, data []byte, mode fs.FileMode) (string, error) {
	before, after := Parts(path)
	file, err := os.CreateTemp(filepath.Dir(path), before+"*"+after)
	if err != nil {
		return "", err
	}
	return file.Name(), finish(file, data, mode)
}

// finish writes all of a new file to the disk and closes it, or removes it.
func finish(file *os.File, data []byte, mode fs.FileMode) error {
	_, err := file.Write(data)
	if err == nil {
		err = file.Chmod(mode)
	}
	if err == nil {
		err = file.Sync()
	}
	if closing := file.Close(); err == nil {
		err = closing
	}
	if err != nil {
		os.Remove(file.Name())
	}
	return err
}

// Link puts a link to target in the place of the file at path, which stays where that fails.
func Link(target, path string) error {
	before, after := Parts(path)
	// A name of its own: what a link cut off has left does not stand in the way.
	part := filepath.Join(filepath.Dir(path), before+"link"+strconv.Itoa(os.Getpid())+after)
	if err := os.Symlink(target, part); err != nil {
		return err
	}
	if err := os.Rename(part, path); err != nil {
		os.Remove(part)
		return err
	}
	return nil
}

// Parts returns how the name of a file that is to take the place of the one at path begins and
// ends. One that is left behind was cut off.
func Parts(path string) (string, string) { return "." + filepath.Base(path) + "-", ".part" }
