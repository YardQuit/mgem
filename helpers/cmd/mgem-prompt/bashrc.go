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
	"time"
)

// A container has its own /etc/profile.d, but sees the computer's below /run/host, and a person's ~/.bashrc is read
// in both. This line loads the prompt there and does nothing anywhere else.
const containerLine = `if [ -e /run/.containerenv ] && [ -r /run/host/etc/profile.d/zz-mgem-prompt.sh ]; then ` +
	`. /run/host/etc/profile.d/zz-mgem-prompt.sh; fi # MGEM: the prompt in toolboxes`

// A ~/.bashrc that is larger than this is left alone.
const maxBashrc = 4 << 20

// beforeRename is called between writing the new file and putting it in place. A test changes the old one there.
var beforeRename = func() {}

// toolboxes tells {"on", "file", "line"}: whether the line is in ~/.bashrc, the file that is written and the line.
// With "on" or "off" it puts the line there or takes it away first, and tells what the file then says.
func toolboxes(arguments []string, out io.Writer) error {
	home := os.Getenv("HOME")
	if !filepath.IsAbs(home) {
		return errors.New("HOME does not name a folder")
	}
	path := filepath.Join(home, ".bashrc")
	// A link, as into a folder of dotfiles, stays: the file that it leads to is written.
	real, err := filepath.EvalSymlinks(path)
	if errors.Is(err, fs.ErrNotExist) {
		if _, linked := os.Lstat(path); linked == nil {
			return errors.New(path + " is a link that leads nowhere")
		}
		real, err = path, nil
	}
	if err != nil {
		return err
	}
	shown := real
	if rest, ok := strings.CutPrefix(real, home+"/"); ok {
		shown = "~/" + rest
	}
	if len(arguments) == 1 {
		var change func(string) (string, error)
		switch arguments[0] {
		case "on":
			change = func(text string) (string, error) {
				if hasLine(text) {
					return text, nil
				}
				if err := whole(text); err != nil {
					return "", fmt.Errorf("%s is not changed: %w", shown, err)
				}
				return withLine(text), nil
			}
		case "off":
			change = func(text string) (string, error) { return withoutLine(text), nil }
		default:
			return errors.New(usage)
		}
		if err := rewrite(real, change); err != nil {
			return err
		}
	}
	text, _, err := readBashrc(real)
	if err != nil {
		return err
	}
	return json.NewEncoder(out).Encode(map[string]any{"on": hasLine(text), "file": shown, "line": containerLine})
}

// readBashrc returns what the file says and the mode that it has, or nothing and the usual one for none.
func readBashrc(path string) (string, fs.FileMode, error) {
	info, err := os.Stat(path)
	if errors.Is(err, fs.ErrNotExist) {
		return "", 0o644, nil
	}
	if err != nil {
		return "", 0, err
	}
	text, err := readSmall(path, maxBashrc)
	return string(text), info.Mode() & (fs.ModePerm | fs.ModeSetuid | fs.ModeSetgid | fs.ModeSticky), err
}

var errChanged = errors.New("changed meanwhile")

// rewrite changes a file as change says. One that another program writes meanwhile is read again.
func rewrite(path string, change func(string) (string, error)) error {
	var err error
	for range 3 {
		var before, after string
		var mode fs.FileMode
		if before, mode, err = readBashrc(path); err != nil {
			return err
		}
		if after, err = change(before); err != nil || after == before {
			return err
		}
		if err = replace(path, before, after, mode); !errors.Is(err, errChanged) {
			return err
		}
	}
	return fmt.Errorf("%s is being written by another program; try again", path)
}

// whole returns why nothing can be put after this text, or nil: its last line must not go on, and no quote, block
// or here-document may be left open. Bash reads it and runs none of it.
func whole(text string) error {
	last := strings.TrimSuffix(text, "\n")
	if (len(last)-len(strings.TrimRight(last, `\`)))%2 == 1 {
		return errors.New("its last line ends in a backslash and goes on")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	command := exec.CommandContext(ctx, "/usr/bin/bash", "--norc", "--noprofile", "-O", "extglob", "-n")
	command.Stdin, command.Env = strings.NewReader(text), []string{"LC_ALL=C"}
	var said strings.Builder
	command.Stderr = &said
	// An open here-document is only warned of.
	if err := command.Run(); err != nil || said.Len() > 0 {
		return errors.New("Bash cannot read it to the end; a quote, a block or a here-document may be open")
	}
	return nil
}

// hasLine tells whether the text loads the prompt, by the line or by one that begins with what it does.
func hasLine(text string) bool {
	loads, _, _ := strings.Cut(containerLine, " #")
	for line := range strings.SplitSeq(text, "\n") {
		if strings.HasPrefix(line, loads) {
			return true
		}
	}
	return false
}

// withLine puts the line last, as a line of its own and ended, so that what is added after it is one of its own.
func withLine(text string) string {
	switch {
	case hasLine(text):
		return text
	case text == "" || strings.HasSuffix(text, "\n"):
		return text + containerLine + "\n"
	}
	return text + "\n" + containerLine + "\n"
}

// withoutLine takes away every line that is the one.
func withoutLine(text string) string {
	var found strings.Builder
	for _, line := range strings.SplitAfter(text, "\n") {
		if strings.TrimSuffix(line, "\n") != containerLine {
			found.WriteString(line)
		}
	}
	return found.String()
}

// replace writes a file whole or not at all: beside it first, and then in its place. It returns errChanged when
// the file no longer says what it did before.
func replace(path, before, text string, mode fs.FileMode) (err error) {
	file, err := os.CreateTemp(filepath.Dir(path), ".bashrc-mgem-*")
	if err != nil {
		return err
	}
	defer func() {
		if err != nil {
			file.Close()
			os.Remove(file.Name())
		}
	}()
	if err = file.Chmod(mode); err != nil {
		return err
	}
	if _, err = file.WriteString(text); err != nil {
		return err
	}
	if err = file.Sync(); err != nil {
		return err
	}
	if err = file.Close(); err != nil {
		return err
	}
	beforeRename()
	if now, _, err := readBashrc(path); err != nil {
		return err
	} else if now != before {
		return errChanged
	}
	return os.Rename(file.Name(), path)
}
