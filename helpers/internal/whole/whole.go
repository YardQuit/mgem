// SPDX-License-Identifier: GPL-3.0-or-later

// Package whole writes files so that they are there whole or not at all.
package whole

import (
	"errors"
	"io/fs"
	"os"
	"path/filepath"
	"strconv"
	"syscall"
	"unsafe"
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
// in one folder. Until then the file has no name at all, so nothing is left of it by whatever ends
// the program.
func Add(name func(int) string, data []byte, mode fs.FileMode) (string, error) {
	file, err := nameless(filepath.Dir(name(1)))
	if err == nil {
		defer file.Close()
		if err := fill(file, data, mode); err != nil {
			return "", err
		}
	}
	for n := 1; n <= mostNames; n++ {
		if file != nil {
			err = giveName(file, name(n))
		}
		if file == nil || err != nil && !errors.Is(err, fs.ErrExist) {
			// The file system has no files without a name, such as that of most memory sticks.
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

// nameless returns a new file in a folder that has no name there.
func nameless(folder string) (*os.File, error) {
	const temporary = 0x400000 | syscall.O_DIRECTORY // O_TMPFILE, which package syscall has not
	fd, err := syscall.Open(folder, temporary|syscall.O_WRONLY|syscall.O_CLOEXEC, 0o600)
	if err != nil {
		return nil, err
	}
	return os.NewFile(uintptr(fd), folder), nil
}

// giveName gives a nameless file a name that no other file has.
func giveName(file *os.File, path string) error {
	from, err := syscall.BytePtrFromString("/proc/self/fd/" + strconv.Itoa(int(file.Fd())))
	if err != nil {
		return err
	}
	to, err := syscall.BytePtrFromString(path)
	if err != nil {
		return err
	}
	const here, follow = -100, 0x400 // AT_FDCWD and AT_SYMLINK_FOLLOW
	at := here
	_, _, failed := syscall.Syscall6(syscall.SYS_LINKAT, uintptr(at), uintptr(unsafe.Pointer(from)), uintptr(at),
		uintptr(unsafe.Pointer(to)), follow, 0)
	if failed != 0 {
		return &fs.PathError{Op: "link", Path: path, Err: failed}
	}
	return nil
}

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

// fill writes all of a new file to the disk.
func fill(file *os.File, data []byte, mode fs.FileMode) error {
	_, err := file.Write(data)
	if err == nil {
		err = file.Chmod(mode)
	}
	if err == nil {
		err = file.Sync()
	}
	return err
}

// finish fills a new file and closes it, or removes it.
func finish(file *os.File, data []byte, mode fs.FileMode) error {
	err := fill(file, data, mode)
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
