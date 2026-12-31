// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"bytes"
	"cmp"
	"errors"
	"fmt"
	"io"
	"io/fs"
	"os"
	"path/filepath"
	"regexp"
	"slices"
	"strconv"
	"strings"
	"syscall"
	"time"

	"mgem/helpers/internal/film"
	"mgem/helpers/internal/whole"
)

// private is the mode of a picture: the screen can have anything on it.
const private = 0o600

// saveNew writes a picture into a folder, which is made when it is missing, under a name with the
// time that no file there has. It returns its path.
func saveNew(folder string, picture []byte, now time.Time) (string, error) {
	if err := makeFolder(folder); err != nil {
		return "", err
	}
	return saveAs(folder, named("screenshot", now), picture)
}

// named returns the name of a file with what was made at this time, without its kind.
func named(what string, now time.Time) string { return what + now.Format("_2006-01-02_15-04-05") }

// makeFolder makes the folder for the pictures where it is missing.
func makeFolder(folder string) error {
	if !filepath.IsAbs(folder) {
		return fmt.Errorf("%q is no whole path of a folder", folder)
	}
	// A link to a folder is a folder. One that leads nowhere is not filled in.
	if err := os.MkdirAll(folder, 0o700); err != nil {
		return reason(folder, err)
	}
	return nil
}

// errStays says that the picture as it was could not be replaced.
var errStays = errors.New("The old picture is still there, with nothing covered.")

// saveOver writes a picture in the place of the one at path when that is a PNG or a JPEG in the folder,
// and otherwise as a new one, since the other may be the only copy or have more in it than one picture.
// There may be none at path. It returns where the picture is, and errStays when the old one is in the
// folder still.
//
// Where links lead decides, not the text of the paths: a link in the folder can point to a picture
// elsewhere, and the folder can be a link. What a link points to is replaced, not the link, as what is
// covered up in the new picture is not to stay in the old.
func saveOver(folder, path string, picture []byte, now time.Time) (saved string, stays, err error) {
	real, lies := within(folder, path)
	if !lies {
		if err := makeFolder(folder); err != nil {
			return "", nil, err
		}
		name := named("screenshot", now)
		if isHeld(path) {
			// It has the name of when it was taken.
			name = stem(path)
		}
		saved, err = saveAs(folder, name, picture)
		return saved, nil, err
	}
	kind := filepath.Ext(real)
	if strings.EqualFold(kind, ".png") {
		if err := whole.Write(real, picture, private); err != nil {
			return "", nil, reason(real, err)
		}
		return real, nil, nil
	}
	saved, err = saveAs(filepath.Dir(real), strings.TrimSuffix(filepath.Base(real), kind), picture)
	if err != nil {
		return "", nil, err
	}
	isJPEG := strings.EqualFold(kind, ".jpg") || strings.EqualFold(kind, ".jpeg")
	if !isJPEG || os.Remove(real) != nil {
		stays = errStays
	}
	return saved, stays, nil
}

// saveHeld copies a picture or a recording that is held in memory to a folder, which is made when it is missing, under
// the name that it has, with a number after it where there is one. It returns its path.
func saveHeld(folder, path string) (string, error) {
	held, err := os.Open(path)
	if err != nil {
		return "", err
	}
	defer held.Close()
	if err := makeFolder(folder); err != nil {
		return "", err
	}
	file, err := whole.New(folder)
	if err != nil {
		return "", reason(folder, err)
	}
	defer file.Close()
	if _, err := io.Copy(file, held); err != nil {
		return "", reason(folder, err)
	}
	saved, err := file.Name(names(folder, stem(path), filepath.Ext(path)), private)
	if err != nil {
		return "", reason(folder, err)
	}
	return saved, nil
}

// stem returns the name of a file without its kind.
func stem(path string) string { return strings.TrimSuffix(filepath.Base(path), filepath.Ext(path)) }

// newest returns the path of the newest file in a folder that has a name with the time, as named and names give it, or
// nothing when there is none. The names tell, so that not every file has to be looked at. What is no file, such as a
// link, does not count: it can lead out of the folder.
func newest(folder, what, kind string) string {
	open, err := os.Open(folder)
	if err != nil {
		return ""
	}
	defer open.Close()
	// What was read before a fault is good.
	all, _ := open.Readdirnames(-1)
	form := regexp.MustCompile("^" + what + `(_\d{4}-\d\d-\d\d_\d\d-\d\d-\d\d)(?:_(\d{1,4}))?` + regexp.QuoteMeta(kind) + "$")
	type one struct {
		name, time string
		number     int
	}
	var found []one
	for _, name := range all {
		if parts := form.FindStringSubmatch(name); parts != nil {
			number, _ := strconv.Atoi(parts[2])
			found = append(found, one{name, parts[1], number})
		}
	}
	slices.SortFunc(found, func(a, b one) int {
		return cmp.Or(cmp.Compare(b.time, a.time), cmp.Compare(b.number, a.number))
	})
	for _, one := range found {
		path := filepath.Join(folder, one.name)
		if facts, err := os.Lstat(path); err == nil && facts.Mode().IsRegular() {
			return path
		}
	}
	return ""
}

// within returns where a file truly is after all links, and whether that is in the folder.
func within(folder, path string) (string, bool) {
	real, _ := filepath.EvalSymlinks(path)
	home, _ := filepath.EvalSymlinks(folder)
	facts, err := os.Lstat(real)
	return real, err == nil && facts.Mode().IsRegular() && home != "" && strings.HasPrefix(real, home+"/")
}

// errNotOurs is about a file that this program cannot have recorded.
var errNotOurs = errors.New("Only recordings in Screenshots are played here.")

// takeRecording copies a recording to a new file, for a program that must not read anything else, and returns how long
// it lasts and how many bytes it has. Without a path to copy it to it does only that. It lies in the folder and begins as
// a GIF. The file is opened once, so that what is copied is what was looked at, whatever is put in its place meanwhile.
func takeRecording(folder, path, to string) (length time.Duration, size int64, err error) {
	// One that waits for somebody to write is not waited for.
	file, err := os.OpenFile(path, os.O_RDONLY|syscall.O_NONBLOCK, 0)
	if err != nil {
		return 0, 0, reason(path, err)
	}
	defer file.Close()
	real, err := os.Readlink(fmt.Sprintf("/proc/self/fd/%d", file.Fd()))
	if err != nil {
		return 0, 0, err
	}
	facts, err := file.Stat()
	if err != nil {
		return 0, 0, err
	}
	// The last picture of a recording can go beyond the largest size.
	most := 2 * largest
	if _, lies := within(folder, real); !lies || !facts.Mode().IsRegular() || facts.Size() > most {
		return 0, 0, errNotOurs
	}
	head := make([]byte, len(film.Begins))
	if _, err := io.ReadFull(file, head); err != nil || string(head) != film.Begins {
		return 0, 0, errNotOurs
	}
	data := io.MultiReader(bytes.NewReader(head), io.LimitReader(file, most))
	if to == "" {
		return film.Length(data), facts.Size(), nil
	}
	copied, err := os.OpenFile(to, os.O_RDWR|os.O_CREATE|os.O_EXCL, private)
	if err != nil {
		return 0, 0, reason(to, err)
	}
	size, err = io.Copy(copied, data)
	if err == nil {
		length = film.Length(io.NewSectionReader(copied, 0, size))
	}
	if err = errors.Join(err, copied.Close()); err != nil {
		os.Remove(to)
		return 0, 0, reason(to, err)
	}
	return length, size, nil
}

// saveAs writes a picture into a folder under a name, or with a number after it where there is one.
func saveAs(folder, name string, picture []byte) (string, error) {
	path, err := whole.Add(names(folder, name, ".png"), picture, private)
	if err != nil {
		return "", reason(folder, err)
	}
	return path, nil
}

// names returns what gives the paths that a file can have in a folder: its name with the kind, and
// then that with a number.
func names(folder, name, kind string) func(int) string {
	return func(n int) string {
		if n > 1 {
			return filepath.Join(folder, fmt.Sprintf("%s_%d%s", name, n, kind))
		}
		return filepath.Join(folder, name+kind)
	}
}

// inMemory returns whether a path leads into the folder for running programs, which is in memory.
func inMemory(path string) bool {
	memory := os.Getenv("XDG_RUNTIME_DIR")
	return memory != "" && (path == memory || strings.HasPrefix(path, memory+"/"))
}

// isHeld returns whether a path is that of a picture which mgem-screenshot holds until it is decided what becomes of it.
// Other things have their place beside that in memory, such as the network shares of GVfs.
func isHeld(path string) bool {
	place, err := filepath.Rel(os.Getenv("XDG_RUNTIME_DIR"), path)
	held, _ := filepath.Match("mgem-screenshot.*/taken/*", place)
	return err == nil && held
}

// reason puts an error about a place into words for the person. What failed in the folder for running programs, which is
// in memory, is about that.
func reason(place string, err error) error {
	at := (*fs.PathError)(nil)
	remembered := errors.As(err, &at) && inMemory(at.Path) || inMemory(place)
	if remembered {
		place = os.Getenv("XDG_RUNTIME_DIR")
	}
	switch {
	case remembered && errors.Is(err, syscall.ENOSPC):
		return fmt.Errorf("there is no room left in %s, which is in memory", place)
	case errors.Is(err, syscall.ENOSPC), errors.Is(err, syscall.EDQUOT):
		return fmt.Errorf("there is no room left on the disk for %s", place)
	case errors.Is(err, fs.ErrPermission), errors.Is(err, syscall.EROFS):
		return fmt.Errorf("%s cannot be written to", place)
	case errors.Is(err, syscall.ENOTDIR), errors.Is(err, fs.ErrExist):
		return fmt.Errorf("%s is no folder", place)
	}
	return err
}
