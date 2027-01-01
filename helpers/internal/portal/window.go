// SPDX-License-Identifier: GPL-3.0-or-later

package portal

import (
	"bufio"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"os/exec"
	"strings"
	"time"
)

// Window is one of MGEM's windows that asks the person something for a program, a process for each question.
//
// It has the question, as JSON, in the file at /proc/self/fd/4, and writes lines to its file descriptor 3: a number
// every second as a sign of life, and its answer as a JSON object.
type Window struct {
	// Command shows it.
	Command []string
	// Starting is how long it may take until its first sign of life, Silence how long it may be between two of them,
	// and Grace how long it may take to end when it is told to.
	Starting, Silence, Grace time.Duration
}

// NewWindow returns the one that a file in MGEM's folder for programs shows.
func NewWindow(file string) Window {
	return Window{Command: []string{"quickshell", "--no-detailed-logs", "--path", "/usr/share/mgem/apps/" + file},
		Starting: 30 * time.Second, Silence: 15 * time.Second, Grace: 2 * time.Second}
}

// longestAnswer is how long the answer of a window may be, which can name thousands of files.
const longestAnswer = 8 << 20

// Ask puts a question to the person and reads the answer into answer. When ctx ends, so does the window. An error
// says that there is no answer, which a window that the person has closed gives too.
func (w Window) Ask(ctx context.Context, question, answer any) error {
	asked, err := unnamed(question)
	if err != nil {
		return err
	}
	defer asked.Close()
	told, tells, err := os.Pipe()
	if err != nil {
		return err
	}
	defer told.Close()
	ctx, end := context.WithCancelCause(ctx)
	defer end(nil)
	hangs := time.AfterFunc(w.Starting, func() { end(errors.New("the window hangs")) })
	defer hangs.Stop()

	heard := make(chan string, 1)
	go func() {
		said, last := bufio.NewScanner(told), ""
		said.Buffer(nil, longestAnswer)
		for said.Scan() {
			hangs.Reset(w.Silence)
			if strings.HasPrefix(said.Text(), "{") {
				last = said.Text()
			}
		}
		heard <- last
	}()

	command := exec.CommandContext(ctx, w.Command[0], w.Command[1:]...)
	imports := "/usr/share/mgem/qml"
	if more := os.Getenv("QML_IMPORT_PATH"); more != "" {
		imports += ":" + more
	}
	// A window with a crash report would be one more to answer.
	command.Env = append(os.Environ(), "QML_IMPORT_PATH="+imports, "QS_DISABLE_CRASH_HANDLER=1")
	command.Stdout, command.Stderr = os.Stderr, os.Stderr
	command.ExtraFiles = []*os.File{tells, asked}
	err = RunTied(ctx, command, w.Grace)
	tells.Close()
	// What the window has started can have the pipe still.
	told.SetReadDeadline(time.Now().Add(time.Second))
	last := <-heard
	if err != nil {
		return fmt.Errorf("the window: %w", err)
	}
	if err := json.Unmarshal([]byte(last), answer); err != nil {
		return errors.New("the window has ended without an answer")
	}
	return nil
}

// unnamed returns a file in memory that has the value as JSON and no name, so that nothing is left of it. The
// environment of a program has no room for a long question.
func unnamed(value any) (*os.File, error) {
	file, err := os.CreateTemp(os.Getenv("XDG_RUNTIME_DIR"), ".mgem-question-")
	if err != nil {
		return nil, err
	}
	os.Remove(file.Name())
	if err := json.NewEncoder(file).Encode(value); err != nil {
		file.Close()
		return nil, err
	}
	return file, nil
}
