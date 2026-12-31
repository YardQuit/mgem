// SPDX-License-Identifier: GPL-3.0-or-later

// Command mgem-autostart says which programs start at login and switches them off and on:
//
//	mgem-autostart list       what starts in this desktop, as JSON
//	mgem-autostart off NAME   NAME, a file in an autostart folder, is not to start
//	mgem-autostart on NAME    it starts again
//	mgem-autostart add ID     an installed program, by the id of its .desktop file, is to start
//
// The files are those of the XDG autostart specification. Which of them start is asked of
// systemd's generator, which makes units of them. Only the person's own folder is written to.
package main

import (
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"os"
)

const usage = "usage: mgem-autostart list | off NAME | on NAME | add ID"

func main() {
	if err := run(os.Args[1:], fromEnvironment(), os.Stdout); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}

func run(arguments []string, f folders, out io.Writer) error {
	switch {
	case len(arguments) == 1 && arguments[0] == "list":
		list, err := f.list()
		if err != nil {
			return err
		}
		return json.NewEncoder(out).Encode(list)
	case len(arguments) == 2 && arguments[0] == "off":
		return f.off(arguments[1])
	case len(arguments) == 2 && arguments[0] == "on":
		return f.on(arguments[1])
	case len(arguments) == 2 && arguments[0] == "add":
		return f.add(arguments[1])
	}
	return errors.New(usage)
}
