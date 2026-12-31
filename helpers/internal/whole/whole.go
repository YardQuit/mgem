// SPDX-License-Identifier: GPL-3.0-or-later

// Package whole writes files so that they are there whole or not at all.
package whole

import (
	"io/fs"
	"os"
	"path/filepath"
)

// Write puts a file with this mode in the place of the one at path, once all of it is on the
// disk. A link there is replaced, and what it points to is left as it is.
func Write(path string, data []byte, mode fs.FileMode) error {
	// Under a name that nobody else has.
	before, after := Parts(path)
	file, err := os.CreateTemp(filepath.Dir(path), before+"*"+after)
	if err != nil {
		return err
	}
	_, err = file.Write(data)
	if err == nil {
		err = file.Chmod(mode)
	}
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

// Parts returns how the name of a file that is to take the place of the one at path begins and
// ends. One that is left behind was cut off.
func Parts(path string) (string, string) { return "." + filepath.Base(path) + "-", ".part" }
