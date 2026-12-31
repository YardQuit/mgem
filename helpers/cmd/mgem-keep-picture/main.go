// SPDX-License-Identifier: GPL-3.0-or-later

// Command mgem-keep-picture keeps a picture of the screen: it cuts it out of what the window
// has written, saves it as a PNG that only the person can read, and copies it.
//
//	mgem-keep-picture [--tell LOCK] new SIZE PART FOLDER   a new file in the folder, named after the time
//	mgem-keep-picture over SIZE PART FOLDER FILE           the same, but in the place of a file of the folder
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
// It ends with 1 when the picture could not be saved. It is copied all the same where that can be
// done, and the reason is on standard error.
package main

import (
	"context"
	"errors"
	"fmt"
	"io"
	"os"
	"os/exec"
	"runtime/debug"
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
	tells, lock := len(arguments) > 1 && arguments[0] == "--tell", 0
	var wrong error
	if tells {
		lock, wrong = strconv.Atoi(arguments[1])
		arguments = arguments[2:]
	}
	if len(arguments) == 4 && arguments[0] == "new" {
		arguments = append(arguments, "")
	} else if len(arguments) != 5 || arguments[0] != "over" {
		wrong = errors.New("no such command")
	}
	if wrong != nil {
		fmt.Fprintln(os.Stderr, "mgem-keep-picture [--tell LOCK] new SIZE PART FOLDER, or over SIZE PART FOLDER FILE,",
			"or say TITLE TEXT")
		os.Exit(2)
	}
	if tells {
		// What has the clipboard lives on.
		syscall.CloseOnExec(lock)
	}
	kept := keep(arguments[0], os.Stdin, arguments[1], arguments[2], arguments[3], arguments[4])
	if tells {
		syscall.Close(lock)
	}
	if kept.path != "" {
		fmt.Println(kept.path)
	}
	for _, problem := range []error{kept.unsaved, kept.uncopied, kept.stays} {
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
			show(kept.path)
		}
	}
	if kept.unsaved != nil {
		os.Exit(1)
	}
}

// outcome is what came of a picture.
type outcome struct {
	// path is where it is, or empty.
	path string
	// unsaved and uncopied say why it is not, or are nil.
	unsaved, uncopied error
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
	go func() { copied <- copyPicture(picture) }()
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

// copyPicture hands a PNG to wl-copy, which goes on by itself for as long as it can be pasted.
func copyPicture(picture []byte) error {
	command := exec.Command("wl-copy", "--type", "image/png")
	in, err := command.StdinPipe()
	if err != nil {
		return err
	}
	if err := command.Start(); err != nil {
		return fmt.Errorf("not copied: %w", err)
	}
	ended := make(chan error, 1)
	go func() {
		_, err := in.Write(picture)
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

// show becomes the window with the picture.
func show(path string) {
	program, err := exec.LookPath("mgem-screenshot")
	if err == nil {
		err = syscall.Exec(program, []string{"mgem-screenshot", path}, os.Environ())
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
