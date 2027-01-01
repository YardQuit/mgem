// SPDX-License-Identifier: GPL-3.0-or-later

// Package whole writes files so that they are there whole or not at all, and reads small ones whole.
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

// Read returns what is in a file of at most this many bytes, for one that somebody else can have put there. A link is not
// followed, which could lead anywhere, and a pipe is not waited for.
func Read(path string, most int) ([]byte, error) {
	return read(path, most, func(uint32) bool { return true })
}

// ReadOf does the same for a file that counts only when it belongs to the owner with this number.
func ReadOf(owner uint32, path string, most int) ([]byte, error) {
	return read(path, most, func(its uint32) bool { return its == owner })
}

func read(path string, most int, right func(owner uint32) bool) ([]byte, error) {
	file, err := os.OpenFile(path, os.O_RDONLY|syscall.O_NOFOLLOW|syscall.O_NONBLOCK, 0)
	if err != nil {
		return nil, err
	}
	defer file.Close()
	about, err := file.Stat()
	if err != nil || !about.Mode().IsRegular() {
		return nil, errors.Join(errors.New(path+" is no file"), err)
	}
	if !right(about.Sys().(*syscall.Stat_t).Uid) {
		return nil, errors.New(path + " belongs to somebody else")
	}
	data, err := io.ReadAll(io.LimitReader(file, int64(most)+1))
	if err == nil && len(data) > most {
		err = errors.New(path + " is too large")
	}
	if err != nil {
		return nil, err
	}
	return data, nil
}

// Write puts a file with this mode in the place of the one at path, once all of it is on the
// disk. A link there is replaced, and what it points to is left as it is.
func Write(path string, data []byte, mode fs.FileMode) error {
	part, err := Beside(path, data, mode)
	if err != nil {
		return err
	}
	if err = part.Place(); err != nil {
		part.Drop()
	}
	return err
}

// Part is a file that is whole on the disk beside its place, and not there yet. So several can be written before the
// first of them takes its place.
type Part struct {
	// At is where the file is until then.
	At   string
	path string
}

// Beside writes a file with this mode that is to take the place of the one at path, as Write does.
func Beside(path string, data []byte, mode fs.FileMode) (*Part, error) {
	at, err := beside(path, data, mode)
	if err != nil {
		return nil, err
	}
	return &Part{At: at, path: path}, nil
}

// Place puts the file in its place.
func (p *Part) Place() error { return os.Rename(p.At, p.path) }

// Drop removes the file, unless it has its place.
func (p *Part) Drop() { os.Remove(p.At) }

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
// program ends before that, however it does. Only where a folder can have no such files, a program that is
// killed while it gives the name leaves a hidden one, as Parts has it.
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
	give := func(path string) error { return giveName(f.file, path) }
	if f.elsewhere {
		// Under its own name only when all of it is there, as whatever ends the program leaves what it has copied.
		part, err := f.copy(name(1), mode)
		if err != nil {
			return "", err
		}
		defer os.Remove(part)
		give = func(path string) error { return takeName(part, path) }
	} else if err := settle(f.file, mode); err != nil {
		return "", err
	}
	for n := 1; ; n++ {
		path := name(n)
		err := f.naming(func() error { return give(path) })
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

// naming gives the file its name with give, unless nobody wants it any longer.
func (f *File) naming(give func() error) error {
	f.lock.Lock()
	defer f.lock.Unlock()
	if f.dropped {
		return ErrDropped
	}
	err := give()
	f.named = err == nil
	return err
}

// copy puts the file into the folder of path under another name, and returns where. It leaves nothing when that fails.
func (f *File) copy(path string, mode fs.FileMode) (string, error) {
	if _, err := f.file.Seek(0, io.SeekStart); err != nil {
		return "", err
	}
	f.lock.Lock()
	if f.dropped {
		f.lock.Unlock()
		return "", ErrDropped
	}
	part, err := newPart(path)
	if err == nil {
		f.at = part.Name()
	}
	f.lock.Unlock()
	if err != nil {
		return "", err
	}
	return f.at, finish(part, wanted{f}, mode)
}

// takeName moves a file to a path where there is none. An empty file keeps the place for it, as not every file system
// can refuse to move a file over another.
func takeName(part, path string) error {
	place, err := os.OpenFile(path, os.O_WRONLY|os.O_CREATE|os.O_EXCL, 0o600)
	if err != nil {
		return err
	}
	place.Close()
	if err = os.Rename(part, path); err != nil {
		os.Remove(path)
	}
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
	file, err := newPart(path)
	if err != nil {
		return "", err
	}
	return file.Name(), finish(file, bytes.NewReader(data), mode)
}

// newPart begins a file that is to have this path, under a name of its own as Parts has it.
func newPart(path string) (*os.File, error) {
	before, after := Parts(path)
	return os.CreateTemp(filepath.Dir(path), before+"*"+after)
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
