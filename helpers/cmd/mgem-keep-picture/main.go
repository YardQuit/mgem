// SPDX-License-Identifier: GPL-3.0-or-later

// Command mgem-keep-picture keeps a picture of the screen: it cuts it out of what the window
// has written, saves it as a PNG that only the person can read, and copies it. It makes recordings
// of the screen too, as moving GIFs, which it copies as files.
//
//	mgem-keep-picture [--tell LOCK] new SIZE PART FOLDER   a new file in the folder, named after the time
//	mgem-keep-picture over SIZE PART FOLDER FILE           the same, but in the place of a file of the folder
//	mgem-keep-picture [--tell LOCK] record SIZE PART FOLDER SCREEN POINTER WINDOW
//	mgem-keep-picture recorded FOLDER FILE COPY            copies such a recording, to be played
//	mgem-keep-picture say TITLE TEXT                       a notice of its own
//
// The pixels are read from the standard input, as a binary PPM. SIZE is what there has to be of
// them, "width,height", and PART what is kept, "left,top,width,height". The path of the file is
// printed. With --tell a notice says what came of it, and mgem-screenshot opens the picture when
// that is clicked; the program waits for that, until there is a newer picture. LOCK is the number of
// the open file by which mgem-screenshot lets one run at a time. It is closed when the picture is saved.
//
// With "over", FILE is replaced only when it is a PNG or a JPEG that truly lies in FOLDER, wherever
// links lead. Any other file stays, and the picture is a new one. FILE can be gone or empty.
//
// A recording is of PART of the screen with the name SCREEN, with the pointer in it when POINTER is "yes".
// WINDOW is empty, or "id,left,above,right,below,x,y" for a window that is followed: its id, as pictures.seen
// in hyprland/pictures.lua has it, how much of what is around it belongs to PART, and where in all that PART
// begins, which is 0,0 unless the edge of the screen cuts it. It ends when the
// button in the menu bar is pressed, when there is a file mgem-recording.stop in $XDG_RUNTIME_DIR, or by
// itself, and stands still for as long as the bar does not show it or a password is asked for.
//
// With "recorded" FILE has to lie in FOLDER and to begin as a GIF, and there is no COPY yet. Else it says why it has made
// none and ends with 1.
//
// It ends with 1 when the picture could not be saved. It is copied all the same where that can be
// done, and the reason is on standard error.
package main

import (
	"context"
	"errors"
	"fmt"
	"io"
	"net/url"
	"os"
	"os/exec"
	"runtime/debug"
	"slices"
	"strconv"
	"syscall"
	"time"
)

func main() {
	arguments := os.Args[1:]
	if len(arguments) == 3 && arguments[0] == "say" {
		if _, err := tell(arguments[1], arguments[2], false); err != nil {
			fmt.Fprintln(os.Stderr, "no notice:", err)
			os.Exit(1)
		}
		return
	}
	if len(arguments) == 4 && arguments[0] == "recorded" {
		if err := takeRecording(arguments[1], arguments[2], arguments[3]); err != nil {
			fmt.Fprintln(os.Stderr, err)
			os.Exit(1)
		}
		return
	}
	tells, lock := len(arguments) > 1 && arguments[0] == "--tell", 0
	var wrong error
	if tells {
		lock, wrong = strconv.Atoi(arguments[1])
		arguments = arguments[2:]
	}
	var work func() outcome
	switch {
	case len(arguments) == 4 && arguments[0] == "new", len(arguments) == 5 && arguments[0] == "over":
		old := append(arguments, "")[4]
		work = func() outcome { return keep(arguments[0], os.Stdin, arguments[1], arguments[2], arguments[3], old) }
	case len(arguments) == 7 && arguments[0] == "record":
		what, err := parseSubject(arguments[4], arguments[1], arguments[2], arguments[6])
		if err != nil {
			wrong = err
		}
		work = func() outcome { return record(what, arguments[3], arguments[5] == "yes") }
	default:
		wrong = errors.New("no such command")
	}
	if wrong != nil {
		fmt.Fprintln(os.Stderr, wrong)
		fmt.Fprintln(os.Stderr, "mgem-keep-picture [--tell LOCK] new SIZE PART FOLDER, over SIZE PART FOLDER FILE,",
			"record SIZE PART FOLDER SCREEN POINTER WINDOW, recorded FOLDER FILE COPY, or say TITLE TEXT")
		os.Exit(2)
	}
	if tells {
		// What has the clipboard lives on.
		syscall.CloseOnExec(lock)
	}
	kept := work()
	if tells {
		syscall.Close(lock)
	}
	if kept.path != "" {
		fmt.Println(kept.path)
	}
	// What was neither saved nor copied for one reason has that twice.
	for _, problem := range slices.Compact([]error{kept.unsaved, kept.uncopied, kept.stays}) {
		if problem != nil {
			fmt.Fprintln(os.Stderr, problem)
		}
	}
	if tells {
		// What waits for a click has no use for the pixels.
		os.Stdin.Close()
		debug.FreeOSMemory()
		title, text := words(kept)
		if clicked, err := tell(title, text, kept.path != ""); err != nil {
			fmt.Fprintln(os.Stderr, "no notice:", err)
		} else if clicked {
			show(kept)
		}
	}
	if kept.unsaved != nil {
		os.Exit(1)
	}
}

// outcome is what came of a picture or a recording.
type outcome struct {
	// path is where it is, or empty.
	path string
	// unsaved and uncopied say why it is not, or are nil.
	unsaved, uncopied error
	// recorded is whether it is a recording, and ended what ended that, or empty when it was the person.
	recorded bool
	ended    string
	// stays says that the picture as it was is there still, or is nil.
	stays error
}

// keep does all but telling the person. The way is "new", or "over" for the place of the old picture.
func keep(way string, pixels io.Reader, size, part, folder, old string) outcome {
	picture, err := cut(pixels, size, part)
	if err != nil {
		return outcome{unsaved: err, uncopied: err}
	}
	copied := make(chan error, 1)
	// The disk can take longer than the person who pastes.
	go func() { copied <- copyAs("image/png", picture) }()
	var kept outcome
	if way == "new" {
		kept.path, kept.unsaved = saveNew(folder, picture, time.Now())
	} else {
		kept.path, kept.stays, kept.unsaved = saveOver(folder, old, picture, time.Now())
	}
	if kept.uncopied = <-copied; kept.uncopied != nil && way == "over" {
		// What is copied is most likely the picture as it was, with all that is covered now.
		kept.uncopied = emptyClipboard()
	}
	return kept
}

// patience is how long the clipboard may take. A test shortens it.
var patience = 5 * time.Second

// copyFile copies a file, to be pasted into a folder or a message.
func copyFile(path string) error {
	list := (&url.URL{Scheme: "file", Path: path}).String() + "\r\n"
	return copyAs("text/uri-list", []byte(list))
}

// copyAs hands data of this kind to wl-copy, which goes on by itself for as long as it can be pasted.
func copyAs(kind string, data []byte) error {
	command := exec.Command("wl-copy", "--type", kind)
	in, err := command.StdinPipe()
	if err != nil {
		return err
	}
	if err := command.Start(); err != nil {
		return fmt.Errorf("not copied: %w", err)
	}
	ended := make(chan error, 1)
	go func() {
		_, err := in.Write(data)
		ended <- errors.Join(err, in.Close(), command.Wait())
	}()
	select {
	case err = <-ended:
	case <-time.After(patience):
		command.Process.Kill()
		err = errors.New("the clipboard does not answer")
	}
	if err != nil {
		return fmt.Errorf("not copied: %w", err)
	}
	return nil
}

// emptyClipboard makes the clipboard forget what it has, and returns what is to be said of it.
func emptyClipboard() error {
	limited, cancel := context.WithTimeout(context.Background(), patience)
	defer cancel()
	if exec.CommandContext(limited, "wl-copy", "--clear").Run() != nil {
		return errors.New("It could not be copied, and the clipboard may still have the picture as it was.")
	}
	return errors.New("It could not be copied, and the clipboard is empty now.")
}

// show becomes the window with the picture, or the one that plays the recording.
func show(kept outcome) {
	program, err := exec.LookPath("mgem-screenshot")
	if err == nil {
		command := []string{"mgem-screenshot", kept.path}
		if kept.recorded {
			command = []string{"mgem-screenshot", "play", kept.path}
		}
		err = syscall.Exec(program, command, os.Environ())
	}
	fmt.Fprintln(os.Stderr, "the window does not open:", err)
}

// cut reads the pixels, of which there are to be as many as size says, and returns a part of them as a PNG.
func cut(pixels io.Reader, size, part string) ([]byte, error) {
	whole, err := parsePart("0,0," + size)
	if err != nil {
		return nil, err
	}
	area, err := parsePart(part)
	if err != nil {
		return nil, err
	}
	picture, err := readPart(pixels, whole.Size(), area)
	if errors.Is(err, io.ErrUnexpectedEOF) || errors.Is(err, io.EOF) {
		return nil, errors.New("the pixels end too early")
	}
	if err != nil {
		return nil, err
	}
	return packed(picture)
}
