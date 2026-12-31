// SPDX-License-Identifier: GPL-3.0-or-later

// Command homeport lists the drives of a computer and the places they are mounted. It only
// reads, and it needs nothing of any desktop:
//
//	homeport list [--json]
package main

import (
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"os"
	"os/signal"
	"strings"
	"syscall"
	"unicode/utf8"
)

const version = "0.1.0"

const help = `Homeport sets up drives to be unlocked and mounted at boot.

Usage: homeport list [--json]

  list        Show the drives and mount points. Changes nothing.
    --json    As JSON, for other programs. Its form may change before version 1.
  --help      Show this text.
  --version   Show the version.
`

// listing is the drives and mount points of a computer at one moment. The JSON form is for
// other programs: its members stand in the order of their names.
type listing struct {
	Drives []drive `json:"drives"`
	// Format is the version of the JSON form. It is 0, and may change, until the first
	// stable release.
	Format      int          `json:"format"`
	MountPoints []mountPoint `json:"mount_points"`
}

// read asks the running system.
func read() (listing, error) {
	found, err := readObjects()
	if err != nil {
		return listing{}, err
	}
	return listing{Drives: drivesFrom(found), MountPoints: readMountPoints()}, nil
}

// asJSON returns the listing as indented JSON, ending in a line break. It fails where a file
// name is not UTF-8, which JSON cannot hold.
func (l listing) asJSON() (string, error) {
	var names []string
	for _, drive := range l.Drives {
		for _, volume := range drive.Volumes {
			names = append(append(names, volume.Device), volume.MountedAt...)
		}
	}
	for _, point := range l.MountPoints {
		names = append(names, point.Path)
	}
	for _, name := range names {
		if !utf8.ValidString(name) {
			return "", fmt.Errorf("the file name %s is not UTF-8, which JSON cannot hold", clean(name))
		}
	}
	var out strings.Builder
	encoder := json.NewEncoder(&out)
	encoder.SetEscapeHTML(false)
	encoder.SetIndent("", "  ")
	if err := encoder.Encode(l); err != nil {
		return "", err
	}
	return escapeSteering(out.String()), nil
}

// escapeSteering writes what could steer a terminal as JSON's own codes, which mean the same.
// The encoder does that for the characters below a space. Those left all stand inside strings,
// since what it writes between them is plain ASCII.
func escapeSteering(text string) string {
	var out strings.Builder
	for _, r := range text {
		if r >= 0x7f && steers(r) {
			fmt.Fprintf(&out, `\u%04x`, r)
		} else {
			out.WriteRune(r)
		}
	}
	return out.String()
}

func answer(arguments []string) (string, error) {
	switch {
	case len(arguments) == 1 && arguments[0] == "list":
		found, err := read()
		if err != nil {
			return "", err
		}
		return found.asText(), nil
	case len(arguments) == 2 && arguments[0] == "list" && arguments[1] == "--json":
		found, err := read()
		if err != nil {
			return "", err
		}
		return found.asJSON()
	case len(arguments) == 0, len(arguments) == 1 && (arguments[0] == "help" || arguments[0] == "-h" || arguments[0] == "--help"):
		return help, nil
	case len(arguments) == 1 && (arguments[0] == "-V" || arguments[0] == "--version"):
		return "homeport " + version + "\n", nil
	}
	return "", errUsage
}

var errUsage = errors.New("unknown command")

// run does what the arguments ask for and returns the status to end with.
func run(arguments []string, out, problems io.Writer) int {
	text, err := answer(arguments)
	if errors.Is(err, errUsage) {
		fmt.Fprintf(problems, "homeport: unknown command: %s\n\n%s", clean(strings.Join(arguments, " ")), help)
		return 2
	}
	if err == nil {
		// A reader that has seen enough, such as head, closes the pipe. That is no error.
		if _, err = io.WriteString(out, text); errors.Is(err, syscall.EPIPE) {
			err = nil
		}
	}
	if err != nil {
		fmt.Fprintf(problems, "homeport: %s\n", clean(err.Error()))
		return 1
	}
	return 0
}

func main() {
	// Without this a closed pipe ends the program by a signal.
	signal.Ignore(syscall.SIGPIPE)
	os.Exit(run(os.Args[1:], os.Stdout, os.Stderr))
}
