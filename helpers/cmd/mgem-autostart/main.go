// SPDX-License-Identifier: GPL-3.0-or-later

// Command mgem-autostart says which programs start at login and switches them off and on:
//
//	mgem-autostart list       what starts in this desktop, as JSON
//	mgem-autostart off NAME   NAME, a file in an autostart folder, is not to start
//	mgem-autostart on NAME    it starts again
//	mgem-autostart add ID     an installed program, by the id of its .desktop file, is to start
//
// The files are those of the XDG autostart specification. Which of them start is asked of
// systemd's generator, which makes units of them. Only the person's own folder is written to. A
// Flatpak that is switched off also has to ask the desktop portal's leave from then on.
package main

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"os"
	"os/signal"
	"syscall"
)

const usage = "usage: mgem-autostart list | off NAME | on NAME | add ID"

func main() {
	// Told to end, as when the page reads anew, it still ends the generator and removes its folder.
	stop, done := signal.NotifyContext(context.Background(), syscall.SIGTERM, syscall.SIGINT, syscall.SIGHUP)
	defer done()
	f, err := fromEnvironment(stop)
	if err == nil {
		err = run(os.Args[1:], f, os.Stdout)
	}
	if err != nil {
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
		return json.NewEncoder(out).Encode(listing{Folders: f.autostart, Programs: list})
	case len(arguments) == 2 && arguments[0] == "off":
		return f.off(arguments[1])
	case len(arguments) == 2 && arguments[0] == "on":
		return f.on(arguments[1])
	case len(arguments) == 2 && arguments[0] == "add":
		return f.add(arguments[1])
	}
	return errors.New(usage)
}
