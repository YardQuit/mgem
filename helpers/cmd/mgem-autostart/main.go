// SPDX-License-Identifier: GPL-3.0-or-later

// Command mgem-autostart says which programs start at login and switches them off and on:
//
//	mgem-autostart list       what starts in this desktop, as JSON
//	mgem-autostart off NAME   NAME, a file in an autostart folder, is not to start
//	mgem-autostart on NAME    it starts again
//	mgem-autostart add ID     an installed program, by the id of its .desktop file, is to start
//	mgem-autostart add-command NAME COMMAND
//	                          COMMAND, typed as in a terminal, is to start and be called NAME
//	mgem-autostart change FILE SHOWN-NAME SHOWN-COMMAND NAME COMMAND
//	                          the person's own FILE gets this name and command
//	mgem-autostart delete FILE SHOWN-NAME SHOWN-COMMAND
//	                          the person's own FILE is removed
//
// The files are those of the XDG autostart specification. Which of them start is asked of
// systemd's generator, which makes units of them. SHOWN-NAME and SHOWN-COMMAND are what was
// listed of the file, and one that has changed since is left as it is. Only the person's own folder
// is written to. A Flatpak that is switched off also has to ask the desktop portal's leave from
// then on.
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

const usage = "usage: mgem-autostart list | off FILE | on FILE | add ID | add-command NAME COMMAND | " +
	"change FILE SHOWN-NAME SHOWN-COMMAND NAME COMMAND | delete FILE SHOWN-NAME SHOWN-COMMAND"

// madeAnyway is what there is to say of a change that has been made all the same.
type madeAnyway string

func (said madeAnyway) Error() string { return string(said) }

func main() {
	// Told to end, as when the page reads anew, it still ends the generator and removes its folder.
	stop, done := signal.NotifyContext(context.Background(), syscall.SIGTERM, syscall.SIGINT, syscall.SIGHUP)
	defer done()
	f, err := fromEnvironment(stop)
	if err == nil {
		err = run(os.Args[1:], f, os.Stdout)
	}
	if code := report(err, os.Stderr); code != 0 {
		os.Exit(code)
	}
}

// report says what went wrong and returns the status to end with.
func report(err error, out io.Writer) int {
	if err == nil {
		return 0
	}
	fmt.Fprintln(out, err)
	// The change was made, so it did not fail, and what is said of it is shown.
	if errors.As(err, new(madeAnyway)) {
		return 0
	}
	return 1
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
	case len(arguments) == 3 && arguments[0] == "add-command":
		return f.addCommand(arguments[1], arguments[2])
	case len(arguments) == 6 && arguments[0] == "change":
		return f.change(arguments[1], arguments[2], arguments[3], arguments[4], arguments[5])
	case len(arguments) == 4 && arguments[0] == "delete":
		return f.delete(arguments[1], arguments[2], arguments[3])
	}
	return errors.New(usage)
}
