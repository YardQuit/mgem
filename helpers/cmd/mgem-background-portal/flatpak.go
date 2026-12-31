// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"errors"
	"fmt"
	"io"
	"io/fs"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"syscall"
	"unicode/utf8"
)

// maxInfo is how large a .flatpak-info may be. Those of Flatpak are a few thousand bytes.
const maxInfo = 64 << 10

// processes is where the kernel shows them. A test has its own.
var processes = "/proc"

// program returns the ID that the desktop portal knows the program of a window by: for a
// Flatpak the name in its sandbox's .flatpak-info, which its window need not have for class,
// and for every other program the class. It is empty for a runtime of Flatpak's that was started
// by itself, which the portal does not count as a program.
func program(w window) (string, error) {
	if w.Pid <= 0 {
		return "", errors.New("its process is not known")
	}
	root := filepath.Join(processes, strconv.Itoa(w.Pid), "root")
	// What is in the sandbox is not to be trusted. A link is not followed, which would lead into
	// the person's own files, and a pipe is not waited for.
	file, err := os.OpenFile(root+"/.flatpak-info", os.O_RDONLY|syscall.O_NOFOLLOW|syscall.O_NONBLOCK, 0)
	if errors.Is(err, fs.ErrNotExist) {
		// No sandbox, unless the process is gone, which leaves nothing to tell by.
		if _, err := os.Stat(root); err != nil {
			return "", err
		}
		return w.Class, nil
	}
	// What is inside a process that keeps its memory to itself, as mgem-terminal does, cannot be
	// looked at. It is in no sandbox of Flatpak's if it has no numbers of processes of its own.
	if errors.Is(err, fs.ErrPermission) && ofTheComputer(w.Pid) {
		return w.Class, nil
	}
	if err != nil {
		return "", err
	}
	defer file.Close()
	if about, err := file.Stat(); err != nil || !about.Mode().IsRegular() {
		return "", errors.Join(errors.New(".flatpak-info is no file"), err)
	}
	text, err := io.ReadAll(io.LimitReader(file, maxInfo+1))
	if err != nil {
		return "", err
	}
	if len(text) > maxInfo {
		return "", errors.New(".flatpak-info is too large")
	}
	name, runtime := nameIn(string(text))
	if name == "" && runtime {
		return "", nil
	}
	if name == "" || !utf8.ValidString(name) || strings.ContainsRune(name, 0) {
		return "", fmt.Errorf("no name of a program in .flatpak-info: %q", name)
	}
	return name, nil
}

// ofTheComputer reports whether a process is in no PID namespace but the one of this program,
// which anybody may read of any process. Flatpak gives each sandbox one of its own.
func ofTheComputer(pid int) bool {
	status, err := os.ReadFile(filepath.Join(processes, strconv.Itoa(pid), "status"))
	if err != nil {
		return false
	}
	for line := range strings.Lines(string(status)) {
		if numbers, found := strings.CutPrefix(line, "NSpid:"); found {
			return len(strings.Fields(numbers)) == 1
		}
	}
	return false
}

// nameIn returns the value of "name" under [Application] in a key file, or "", and whether the
// file has a group [Runtime].
func nameIn(text string) (name string, runtime bool) {
	group := ""
	for line := range strings.Lines(text) {
		line = strings.TrimSpace(line)
		if strings.HasPrefix(line, "[") {
			group = line
			runtime = runtime || group == "[Runtime]"
		} else if key, value, found := strings.Cut(line, "="); found && group == "[Application]" &&
			strings.TrimSpace(key) == "name" {
			name = strings.TrimSpace(value)
		}
	}
	return name, runtime
}
