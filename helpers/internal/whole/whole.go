// SPDX-License-Identifier: GPL-3.0-or-later

// Package whole writes files so that they are there whole or not at all.
package whole

import (
	"bytes"
	"errors"
	"io"
	"io/fs"
	"os"
	"path/filepath"
	"strconv"
	"sync"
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
	file, err := New(filepath.Dir(name(1)))
	if err != nil {
		return "", err
	}
	defer file.Close()
	if _, err := file.Write(data); err != nil {
		return "", err
	}
	return file.Name(name, mode)
}

// File is a file that is written bit by bit and has no name until it is whole. It goes when the
// program ends before that, however it does.
type File struct {
	file *os.File
	// elsewhere is whether it is not in its folder yet, as the file system there has no files without a
	// name, such as that of most memory sticks.
	elsewhere bool

	// lock holds what follows together: where it is being copied to, whether it has its name, and whether nobody
	// wants it any longer.
	lock           sync.Mutex
	at             string
	named, dropped bool
}

// ErrDropped says that a file got no name because Drop came first.
var ErrDropped = errors.New("the file was dropped")

// New begins a file for a folder.
func New(folder string) (*File, error) {
	file, err := nameless(folder)
	elsewhere := errors.Is(err, syscall.EOPNOTSUPP) || errors.Is(err, syscall.EISDIR)
	if elsewhere {
		// In memory, and only the person can look into it.
		file, err = nameless(os.Getenv("XDG_RUNTIME_DIR"))
	}
	if err != nil {
		return nil, err
	}
	return &File{file: file, elsewhere: elsewhere}, nil
}

func (f *File) Write(data []byte) (int, error) { return f.file.Write(data) }

// Name gives the file its name and mode as Add does, once all of it is on the disk.
func (f *File) Name(name func(int) string, mode fs.FileMode) (string, error) {
	give := f.link
	if f.elsewhere {
		give = func(path string) error { return f.copy(path, mode) }
	} else if err := settle(f.file, mode); err != nil {
		return "", err
	}
	for n := 1; ; n++ {
		path := name(n)
		err := give(path)
		if err == nil {
			return path, nil
		}
		if n == mostNames || !errors.Is(err, fs.ErrExist) {
			return "", err
		}
	}
}

// Drop says that the file is not wanted any longer, and returns false when it has its name already. Name can be at work
// meanwhile, and then returns ErrDropped. Nothing is left of the file from that moment on, however long Name takes.
func (f *File) Drop() bool {
	f.lock.Lock()
	defer f.lock.Unlock()
	if f.named {
		return false
	}
	f.dropped = true
	if f.at != "" {
		os.Remove(f.at)
	}
	return true
}

// link gives the file a name in its folder.
func (f *File) link(path string) error {
	f.lock.Lock()
	defer f.lock.Unlock()
	if f.dropped {
		return ErrDropped
	}
	err := giveName(f.file, path)
	f.named = err == nil
	return err
}

// copy puts the file where there is none yet, and leaves nothing when that fails.
func (f *File) copy(path string, mode fs.FileMode) error {
	if _, err := f.file.Seek(0, io.SeekStart); err != nil {
		return err
	}
	f.lock.Lock()
	if f.dropped {
		f.lock.Unlock()
		return ErrDropped
	}
	file, err := os.OpenFile(path, os.O_WRONLY|os.O_CREATE|os.O_EXCL, mode)
	if err == nil {
		f.at = path
	}
	f.lock.Unlock()
	if err != nil {
		return err
	}
	err = finish(file, wanted{f}, mode)
	f.lock.Lock()
	defer f.lock.Unlock()
	f.at = ""
	if f.dropped {
		return ErrDropped
	}
	f.named = err == nil
	return err
}

// wanted reads a file for as long as nobody has dropped it, so that a slow disk is not written to for nothing.
type wanted struct{ *File }

func (w wanted) Read(into []byte) (int, error) {
	w.lock.Lock()
	dropped := w.dropped
	w.lock.Unlock()
	if dropped {
		return 0, ErrDropped
	}
	return w.file.Read(into)
}

// Close lets go of the file. One without a name is gone then.
func (f *File) Close() error { return f.file.Close() }

// mostNames is how many paths Add tries.
const mostNames = 1000

// nameless returns a new file in a folder that has no name there.
func nameless(folder string) (*os.File, error) {
	const temporary = 0x400000 | syscall.O_DIRECTORY // O_TMPFILE, which package syscall has not
	fd, err := syscall.Open(folder, temporary|syscall.O_RDWR|syscall.O_CLOEXEC, 0o600)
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

// beside writes data to a file with a name that nobody else has, in the folder of path, and returns
// where that is.
func beside(path string, data []byte, mode fs.FileMode) (string, error) {
	before, after := Parts(path)
	file, err := os.CreateTemp(filepath.Dir(path), before+"*"+after)
	if err != nil {
		return "", err
	}
	return file.Name(), finish(file, bytes.NewReader(data), mode)
}

// settle gives a file its mode and waits until all of it is on the disk.
func settle(file *os.File, mode fs.FileMode) error {
	if err := file.Chmod(mode); err != nil {
		return err
	}
	return file.Sync()
}

// finish fills a new file and closes it, or removes it.
func finish(file *os.File, data io.Reader, mode fs.FileMode) error {
	_, err := io.Copy(file, data)
	if err == nil {
		err = settle(file, mode)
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
