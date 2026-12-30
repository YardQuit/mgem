// SPDX-License-Identifier: GPL-3.0-or-later

// Command mgem-keep-notices takes the notices of programs, org.freedesktop.Notifications, for
// mgem-shell: mgem-keep-notices FILE FOLDER SCRIPT. It keeps them in FILE and their pictures in
// FOLDER, and SCRIPT is Pictures/icons.py, which reads those that are files.
//
// It takes wishes on its standard input, a JSON object on each line, as keeper.asked has them,
// and serves nobody before the first "rules". It prints a JSON object on each line:
//
//	serving            whether programs send their notices here, or to another program
//	unread, latest     how many were not read, and the newest of them
//	show, comes        a notice for the screen, or, without "comes", what it is like now if it is
//	                   there; "passing" for one that is kept nowhere else
//	gone               the numbers of those that are not to be on the screen any more
//
// It ends when its input does, with everything written down. What notices say is in FILE and in
// what it prints for the shell, and in no log.
package main

import (
	"errors"
	"fmt"
	"io"
	"os"
	"os/signal"
	"path/filepath"
	"runtime/debug"
	"slices"
	"syscall"
	"time"

	"mgem/helpers/internal/dbus"
	"mgem/helpers/internal/lines"
)

const (
	// maxMessage is how large a call may be, with the picture in it: 1400 points along each side.
	maxMessage = 8 << 20
	// maxWish is how long a line from the shell may be.
	maxWish = 1 << 17
	// How soon the shell is told of what happens, and the file written: after a moment, since much
	// can happen at once, and not more often than that. Helper.qml ends a helper that says too much.
	tellAfter, tellPause = 50 * time.Millisecond, 250 * time.Millisecond
	saveAfter, savePause = 100 * time.Millisecond, 2 * time.Second
	// How often it is looked for what is too old.
	tidyPause = 6 * time.Hour
)

func main() {
	// Pictures wait in memory until they are made smaller.
	debug.SetMemoryLimit(200 << 20)
	// When the shell ends there is still something to write down.
	signal.Ignore(syscall.SIGPIPE)
	if err := run(os.Args[1:], os.Stdin, os.Stdout); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}

func run(arguments []string, in io.Reader, out io.Writer) error {
	relative := func(path string) bool { return !filepath.IsAbs(path) }
	if len(arguments) != 3 || slices.ContainsFunc(arguments, relative) {
		return errors.New("usage: mgem-keep-notices FILE FOLDER SCRIPT, each a whole path")
	}
	bus, err := dbus.Session()
	if err != nil {
		return err
	}
	defer bus.Close()
	bus.MaxBody = maxMessage
	id, err := bus.Ask("GetId")
	if err != nil {
		return err
	}
	pictures := newPictures(arguments[1], arguments[2])
	k := newKeeper(bus, id, lines.Unblocked(out), arguments[0])
	k.pictures = pictures
	return keep(k, bus, in, pictures.done)
}

// keep passes on what comes to the keeper, one thing at a time, until the input ends.
func keep(k *keeper, bus *dbus.Conn, in io.Reader, pictures <-chan drawn) error {
	messages, wishes := make(chan *dbus.Message), make(chan string)
	lost := make(chan error, 1)
	go func() {
		for {
			m, err := bus.Read()
			if err != nil {
				lost <- err
				return
			}
			messages <- m
		}
	}()
	go lines.Read(in, maxWish, wishes)
	defer k.end()

	k.follow()
	tidy := time.NewTicker(tidyPause)
	defer tidy.Stop()
	var telling, saving <-chan time.Time
	var told, saved time.Time
	for {
		select {
		case m := <-messages:
			k.heard(m)
		case found := <-pictures:
			k.picture(found)
		case line, open := <-wishes:
			if !open {
				return nil
			}
			k.asked(line)
			// Whoever asked is looking at it in the file.
			if k.unsaved {
				k.save()
			}
		case <-telling:
			telling, told = nil, time.Now()
			k.tell()
		case <-saving:
			saving, saved = nil, time.Now()
			k.save()
		case <-tidy.C:
			k.tidy()
		case err := <-lost:
			return fmt.Errorf("the session bus: %w", err)
		}
		if k.untold() && telling == nil {
			telling = time.After(max(tellAfter, tellPause-time.Since(told)))
		}
		if k.unsaved && saving == nil {
			saving = time.After(max(saveAfter, savePause-time.Since(saved)))
		}
	}
}
