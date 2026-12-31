// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"encoding/json"
	"errors"
	"io"
	"io/fs"
	"os"
	"path/filepath"
	"strings"
)

// A container has its own /etc/profile.d, but sees the computer's below /run/host, and a person's ~/.bashrc is read
// in both. This line loads the prompt there and does nothing anywhere else.
const containerLine = `if [ -e /run/.containerenv ] && [ -r /run/host/etc/profile.d/zz-mgem-prompt.sh ]; then ` +
	`. /run/host/etc/profile.d/zz-mgem-prompt.sh; fi # MGEM: the prompt in toolboxes`

// A ~/.bashrc that is larger than this is left alone.
const maxBashrc = 4 << 20

// toolboxes tells {"on", "file", "line"}: whether the line is in ~/.bashrc, the file that is written and the line.
// With "on" or "off" it puts the line there or takes it away first.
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
	mode := fs.FileMode(0o644)
	var text []byte
	if info, err := os.Stat(real); err == nil {
		mode = info.Mode() & (fs.ModePerm | fs.ModeSetuid | fs.ModeSetgid | fs.ModeSticky)
		if text, err = readSmall(real, maxBashrc); err != nil {
			return err
		}
	} else if !errors.Is(err, fs.ErrNotExist) {
		return err
	}
	on := hasLine(string(text))
	if len(arguments) == 1 {
		var wanted string
		switch arguments[0] {
		case "on":
			wanted = withLine(string(text))
		case "off":
			wanted = withoutLine(string(text))
		default:
			return errors.New(usage)
		}
		if wanted != string(text) {
			if err := replace(real, wanted, mode); err != nil {
				return err
			}
		}
		on = arguments[0] == "on"
	}
	shown := real
	if rest, ok := strings.CutPrefix(real, home+"/"); ok {
		shown = "~/" + rest
	}
	return json.NewEncoder(out).Encode(map[string]any{"on": on, "file": shown, "line": containerLine})
}

// hasLine tells whether the line that loads the prompt is in the text.
func hasLine(text string) bool {
	for line := range strings.SplitSeq(text, "\n") {
		if line == containerLine {
			return true
		}
	}
	return false
}

// withLine puts the line last. A file that ends without a newline is left ending without one, so that taking the
// line away again gives back what was there.
func withLine(text string) string {
	switch {
	case hasLine(text):
		return text
	case text == "" || strings.HasSuffix(text, "\n"):
		return text + containerLine + "\n"
	}
	return text + "\n" + containerLine
}

// withoutLine takes the line away, and the newline that withLine put before it.
func withoutLine(text string) string {
	lines := strings.SplitAfter(text, "\n")
	var found strings.Builder
	for i, line := range lines {
		switch {
		case line == containerLine+"\n":
		case line == containerLine && i == len(lines)-1:
			return strings.TrimSuffix(found.String(), "\n")
		default:
			found.WriteString(line)
		}
	}
	return found.String()
}

// replace writes a file whole or not at all: beside it first, and then in its place.
func replace(path, text string, mode fs.FileMode) (err error) {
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
	return os.Rename(file.Name(), path)
}
