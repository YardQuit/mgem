// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"io/fs"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"syscall"
	"time"

	"mgem/helpers/internal/whole"
)

// rcLine is a line for ~/.bashrc that loads the prompt. What comes before its comment is what it does.
type rcLine string

const (
	// A container has its own /etc/profile.d, but sees the computer's below /run/host, and a person's ~/.bashrc is
	// read in both. This line loads the prompt there and does nothing anywhere else.
	containerLine rcLine = `if [ -e /run/.containerenv ] && [ -r /run/host/etc/profile.d/zz-mgem-prompt.sh ]; then ` +
		`. /run/host/etc/profile.d/zz-mgem-prompt.sh; fi # MGEM: the prompt in toolboxes`
	// This one loads what "install" has put into the home folder, and does nothing once that is gone.
	accountLine rcLine = `if [ -r ~/.local/share/mgem/mgem-prompt.sh ]; then ` +
		`. ~/.local/share/mgem/mgem-prompt.sh; fi # MGEM: the prompt`
)

// A ~/.bashrc that is larger than this is left alone.
const maxBashrc = 4 << 20

// beforeRename is called between writing the new file and putting it in place. A test changes the old one there.
var beforeRename = func() {}

// toolboxes tells {"on", "file", "line"}: whether the line is in ~/.bashrc, the file that is written and the line.
// With "on" or "off" it puts the line there or takes it away first, and tells what the file then says.
func toolboxes(arguments []string, out io.Writer) error {
	home, err := homeFolder()
	if err != nil {
		return err
	}
	rc, err := findBashrc(home)
	if err != nil {
		return err
	}
	if len(arguments) == 1 {
		unlock, err := lockHome(home)
		if err != nil {
			return err
		}
		defer unlock()
		sweepBeside(rc.path)
		switch arguments[0] {
		case "on":
			err = rc.add(containerLine)
		case "off":
			err = rc.take(containerLine)
		default:
			err = errors.New(usage)
		}
		if err != nil {
			return err
		}
	}
	text, _, err := rc.read()
	if err != nil {
		return err
	}
	return json.NewEncoder(out).Encode(map[string]any{"on": containerLine.in(text), "file": rc.shown,
		"line": containerLine})
}

// homeFolder returns the home folder of the person.
func homeFolder() (string, error) {
	home := os.Getenv("HOME")
	if !filepath.IsAbs(home) {
		return "", errors.New("HOME does not name a folder")
	}
	return filepath.Clean(home), nil
}

// lockName is the file in the home folder that is locked while something there is changed. Only the person can open it,
// so no other account can hold the lock. One that is left by a kill is taken over, and goes with the next lock.
const lockName = ".mgem-prompt.lock"

// lockHome keeps another mgem-prompt from changing the same home folder until what it returns is called.
func lockHome(home string) (func(), error) {
	path := filepath.Join(home, lockName)
	for {
		file, err := os.OpenFile(path, os.O_RDWR|os.O_CREATE|syscall.O_NOFOLLOW, 0o600)
		if errors.Is(err, fs.ErrPermission) || errors.Is(err, syscall.EROFS) {
			// The home folder cannot be written in, which still leaves a ~/.bashrc that is a link out of it, or the
			// file is another account's. It goes on without a lock.
			return func() {}, nil
		}
		if errors.Is(err, syscall.ELOOP) || errors.Is(err, syscall.EISDIR) {
			return nil, errors.New("~/" + lockName + " is a link or a folder, and a file of that name is needed for a " +
				"moment; it is not MGEM's and can be removed")
		}
		if err != nil {
			return nil, err
		}
		// Some network disks have no locks. There it goes on without one.
		if err := syscall.Flock(int(file.Fd()), syscall.LOCK_EX|syscall.LOCK_NB); err == syscall.EWOULDBLOCK {
			file.Close()
			return nil, errors.New("another mgem-prompt is changing this home folder; try again when it has ended")
		}
		mine, err := file.Stat()
		if err != nil {
			file.Close()
			return nil, err
		}
		if now, err := os.Lstat(path); err == nil && os.SameFile(mine, now) {
			return func() {
				os.Remove(path)
				file.Close()
			}, nil
		}
		// The one before has ended and removed it between the two steps.
		file.Close()
	}
}

// bashrc is the file that Bash reads at its start.
type bashrc struct {
	path string
	// shown is the path as a person knows it.
	shown string
}

// findBashrc returns the ~/.bashrc of a home folder, which may not be there yet. A link, as into a folder of dotfiles,
// stays: the file that it leads to is the one.
func findBashrc(home string) (*bashrc, error) {
	path := filepath.Join(home, ".bashrc")
	real, err := filepath.EvalSymlinks(path)
	if errors.Is(err, fs.ErrNotExist) {
		if _, linked := os.Lstat(path); linked == nil {
			return nil, errors.New(path + " is a link that leads nowhere")
		}
		real, err = path, nil
	}
	if err != nil {
		return nil, err
	}
	rc := &bashrc{path: real, shown: real}
	if rest, ok := strings.CutPrefix(real, home+"/"); ok {
		rc.shown = "~/" + rest
	}
	return rc, nil
}

// read returns what the file says and the mode that it has, or nothing and the usual one for none.
func (rc *bashrc) read() (string, fs.FileMode, error) {
	info, err := os.Stat(rc.path)
	if errors.Is(err, fs.ErrNotExist) {
		return "", 0o644, nil
	}
	if err != nil {
		return "", 0, err
	}
	text, err := readSmall(rc.path, maxBashrc)
	return string(text), info.Mode() & (fs.ModePerm | fs.ModeSetuid | fs.ModeSetgid | fs.ModeSticky), err
}

// group returns the number of the file's group, or -1 for none.
func (rc *bashrc) group() int {
	info, err := os.Stat(rc.path)
	if err != nil {
		return -1
	}
	return int(info.Sys().(*syscall.Stat_t).Gid)
}

// add puts the line last, unless it is there.
func (rc *bashrc) add(line rcLine) error {
	return rc.rewrite(func(text string) (string, error) { return rc.with(line, text) })
}

// take takes the line away.
func (rc *bashrc) take(line rcLine) error {
	return rc.rewrite(func(text string) (string, error) { return line.takenFrom(text), nil })
}

// ready returns why the line cannot be added, or nil. It changes nothing.
func (rc *bashrc) ready(line rcLine) error {
	before, _, err := rc.read()
	if err != nil {
		return err
	}
	after, err := rc.with(line, before)
	if err != nil || after == before {
		return err
	}
	return rc.open()
}

func (rc *bashrc) with(line rcLine, text string) (string, error) {
	if line.in(text) {
		return text, nil
	}
	if err := goesOn(text); err != nil {
		return "", fmt.Errorf("nothing can be added to %s: %w", rc.shown, err)
	}
	return line.addedTo(text), nil
}

// open returns why the file is not to be written, or nil. Somebody who took the right to write away meant it, though
// a new file could take its place.
func (rc *bashrc) open() error {
	const write = 2
	if err := syscall.Access(rc.path, write); err != nil && err != syscall.ENOENT {
		return fmt.Errorf("%s is write-protected", rc.shown)
	}
	if syscall.Access(filepath.Dir(rc.path), write) != nil {
		return fmt.Errorf("nothing can be written in the folder of %s", rc.shown)
	}
	return nil
}

var errChanged = errors.New("changed meanwhile")

// rewrite changes the file as change says. One that another program writes meanwhile is read again.
func (rc *bashrc) rewrite(change func(string) (string, error)) error {
	for range 3 {
		before, mode, err := rc.read()
		if err != nil {
			return err
		}
		after, err := change(before)
		if err != nil || after == before {
			return err
		}
		if err = rc.open(); err != nil {
			return err
		}
		if err = rc.replace(before, after, mode); !errors.Is(err, errChanged) {
			return err
		}
	}
	return fmt.Errorf("%s is being written by another program; try again", rc.shown)
}

// replace writes the file whole or not at all: beside it first, and then in its place. It returns errChanged when
// the file no longer says what it did before.
func (rc *bashrc) replace(before, text string, mode fs.FileMode) error {
	// The rights of the group come once the file has the group of the old one. In another there can be other people.
	part, err := whole.Beside(rc.path, []byte(text), mode&^0o070)
	if err != nil {
		return err
	}
	defer part.Drop()
	if os.Chown(part.At, -1, rc.group()) == nil {
		if err := os.Chmod(part.At, mode); err != nil {
			return err
		}
	}
	beforeRename()
	if now, _, err := rc.read(); err != nil {
		return err
	} else if now != before {
		return errChanged
	}
	return part.Place()
}

// findBash returns the system's Bash, or an empty text where there is none.
func findBash() string {
	for _, path := range []string{"/usr/bin/bash", "/bin/bash", "/usr/local/bin/bash"} {
		if info, err := os.Stat(path); err == nil && info.Mode().IsRegular() && info.Mode()&0o111 != 0 {
			return path
		}
	}
	return ""
}

// goesOn returns why nothing can be put after this text, or nil: its last line must not go on, and no quote, block
// or here-document may be left open. Bash reads it and runs none of it.
func goesOn(text string) error {
	last := strings.TrimSuffix(text, "\n")
	if (len(last)-len(strings.TrimRight(last, `\`)))%2 == 1 {
		return errors.New("its last line ends in a backslash and goes on")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	command := exec.CommandContext(ctx, findBash(), "--norc", "--noprofile", "-O", "extglob", "-n")
	command.Stdin, command.Env = strings.NewReader(text), []string{"LC_ALL=C"}
	var said strings.Builder
	command.Stderr = &said
	// An open here-document is only warned of.
	if err := command.Run(); err != nil || said.Len() > 0 {
		return errors.New("Bash cannot read it to the end; a quote, a block or a here-document may be open")
	}
	return nil
}

// in tells whether the text loads the prompt, by the line or by one that begins with what it does.
func (l rcLine) in(text string) bool {
	loads, _, _ := strings.Cut(string(l), " #")
	for line := range strings.SplitSeq(text, "\n") {
		if strings.HasPrefix(line, loads) {
			return true
		}
	}
	return false
}

// addedTo puts the line last, as a line of its own and ended, so that what is added after it is one of its own.
func (l rcLine) addedTo(text string) string {
	if text != "" && !strings.HasSuffix(text, "\n") {
		text += "\n"
	}
	return text + string(l) + "\n"
}

// takenFrom takes away every line that is the one.
func (l rcLine) takenFrom(text string) string {
	var found strings.Builder
	for _, line := range strings.SplitAfter(text, "\n") {
		if strings.TrimSuffix(line, "\n") != string(l) {
			found.WriteString(line)
		}
	}
	return found.String()
}
