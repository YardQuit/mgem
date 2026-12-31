// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"bytes"
	"errors"
	"fmt"
	"io"
	"io/fs"
	"os"
	"path/filepath"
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
		saved, err = saveNew(folder, picture, now)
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

// within returns where a file truly is after all links, and whether that is in the folder.
func within(folder, path string) (string, bool) {
	real, _ := filepath.EvalSymlinks(path)
	home, _ := filepath.EvalSymlinks(folder)
	facts, err := os.Lstat(real)
	return real, err == nil && facts.Mode().IsRegular() && home != "" && strings.HasPrefix(real, home+"/")
}

// errNotOurs is about a file that this program cannot have recorded.
var errNotOurs = errors.New("Only recordings in Screenshots are played here.")

// takeRecording copies a recording to a new file, for a program that must not read anything else. It lies in the folder
// and begins as a GIF. The file is opened once, so that what is copied is what was looked at, whatever is put in its
// place meanwhile.
func takeRecording(folder, path, to string) (err error) {
	// One that waits for somebody to write is not waited for.
	file, err := os.OpenFile(path, os.O_RDONLY|syscall.O_NONBLOCK, 0)
	if err != nil {
		return reason(path, err)
	}
	defer file.Close()
	real, err := os.Readlink(fmt.Sprintf("/proc/self/fd/%d", file.Fd()))
	if err != nil {
		return err
	}
	facts, err := file.Stat()
	if err != nil {
		return err
	}
	// The last picture of a recording can go beyond the largest size.
	most := 2 * largest
	if _, lies := within(folder, real); !lies || !facts.Mode().IsRegular() || facts.Size() > most {
		return errNotOurs
	}
	head := make([]byte, len(film.Begins))
	if _, err := io.ReadFull(file, head); err != nil || string(head) != film.Begins {
		return errNotOurs
	}
	copied, err := os.OpenFile(to, os.O_WRONLY|os.O_CREATE|os.O_EXCL, private)
	if err != nil {
		return reason(to, err)
	}
	_, err = io.Copy(copied, io.MultiReader(bytes.NewReader(head), io.LimitReader(file, most)))
	if err = errors.Join(err, copied.Close()); err != nil {
		os.Remove(to)
		return reason(to, err)
	}
	return nil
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

// reason puts an error about a place into words for the person. What failed in the folder for running programs, which is
// in memory, is about that.
func reason(place string, err error) error {
	memory, at := os.Getenv("XDG_RUNTIME_DIR"), (*fs.PathError)(nil)
	inMemory := memory != "" && errors.As(err, &at) && (at.Path == memory || strings.HasPrefix(at.Path, memory+"/"))
	if inMemory {
		place = memory
	}
	switch {
	case inMemory && errors.Is(err, syscall.ENOSPC):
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
