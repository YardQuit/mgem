// SPDX-License-Identifier: GPL-3.0-or-later

// Command mgem-keep-picture keeps a picture of the screen: it cuts it out of what the window
// has written, saves it as a PNG that only the person can read, and copies it.
//
//	mgem-keep-picture [--tell] new PART FOLDER   a new file in the folder, named after the time
//	mgem-keep-picture over PART FILE             in the place of a file
//	mgem-keep-picture say REASON                 a notice that there is no picture, and why
//
// The pixels are read from the standard input, as a binary PPM. PART is what is kept of them,
// "left,top,width,height" in pixels. The path of the file is printed. With --tell a notice says
// what came of it, and mgem-screenshot opens the picture when that is clicked; the program waits
// for that.
//
// It ends with 1 when the picture could not be saved. It is copied all the same where that can be
// done, and the reason is on standard error.
package main

import (
	"errors"
	"fmt"
	"io"
	"os"
	"os/exec"
	"runtime/debug"
	"syscall"
	"time"
)

func main() {
	arguments := os.Args[1:]
	if len(arguments) == 2 && arguments[0] == "say" {
		if _, err := tell(outcome{unsaved: errors.New(arguments[1]), uncopied: errNone}); err != nil {
			fmt.Fprintln(os.Stderr, "no notice:", err)
			os.Exit(1)
		}
		return
	}
	tells := len(arguments) > 0 && arguments[0] == "--tell"
	if tells {
		arguments = arguments[1:]
	}
	if len(arguments) != 3 || arguments[0] != "new" && arguments[0] != "over" {
		fmt.Fprintln(os.Stderr, "mgem-keep-picture [--tell] new PART FOLDER, or over PART FILE, or say REASON")
		os.Exit(2)
	}
	kept := keep(arguments[0], os.Stdin, arguments[1], arguments[2])
	if kept.path != "" {
		fmt.Println(kept.path)
	}
	for _, problem := range []error{kept.unsaved, kept.uncopied} {
		if problem != nil {
			fmt.Fprintln(os.Stderr, problem)
		}
	}
	if tells {
		// What waits for a click has no use for the pixels.
		os.Stdin.Close()
		debug.FreeOSMemory()
		if clicked, err := tell(kept); err != nil {
			fmt.Fprintln(os.Stderr, "no notice:", err)
		} else if clicked && kept.path != "" {
			show(kept.path)
		}
	}
	if kept.unsaved != nil {
		os.Exit(1)
	}
}

// errNone says that there was no picture to copy.
var errNone = errors.New("no picture")

// outcome is what came of a picture.
type outcome struct {
	// path is where it is, or empty.
	path string
	// unsaved and uncopied say why it is not, or are nil.
	unsaved, uncopied error
}

// keep does all but telling the person.
func keep(way string, pixels io.Reader, part, target string) outcome {
	picture, err := cut(pixels, part)
	if err != nil {
		return outcome{unsaved: err, uncopied: err}
	}
	copied := make(chan error, 1)
	// The disk can take longer than the person who pastes.
	go func() { copied <- copyPicture(picture) }()
	var kept outcome
	if way == "new" {
		kept.path, kept.unsaved = saveNew(target, picture, time.Now())
	} else {
		kept.path, kept.unsaved = saveOver(target, picture)
	}
	kept.uncopied = <-copied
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

// show becomes the window with the picture.
func show(path string) {
	program, err := exec.LookPath("mgem-screenshot")
	if err == nil {
		err = syscall.Exec(program, []string{"mgem-screenshot", path}, os.Environ())
	}
	fmt.Fprintln(os.Stderr, "the window does not open:", err)
}

// cut reads the pixels and returns the part of them as a PNG.
func cut(pixels io.Reader, part string) ([]byte, error) {
	area, err := parsePart(part)
	if err != nil {
		return nil, err
	}
	picture, err := readPart(pixels, area)
	if errors.Is(err, io.ErrUnexpectedEOF) || errors.Is(err, io.EOF) {
		return nil, errors.New("the pixels end too early")
	}
	if err != nil {
		return nil, err
	}
	return packed(picture)
}
