// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"os/exec"
	"strings"
	"time"

	"mgem/helpers/internal/lines"
	"mgem/helpers/internal/portal"
)

// answer is what the window says at its end.
type answer struct {
	// Answer is "allow" or "deny" for the two buttons, and something else when it ended without.
	Answer string `json:"answer"`
	// Chosen has for each choice the place of the option that was chosen, where it was allowed.
	Chosen []int `json:"chosen"`
}

const page = "/usr/share/mgem/apps/permission.qml"

// window is the command that shows a question. A test has its own.
var window = []string{"quickshell", "--no-detailed-logs", "--path", page}

// How long a question stays without an answer, how long the window may take to start and then between
// two signs of life, and how long it may take to end. A test shortens them.
var (
	patience = 5 * time.Minute
	starting = 15 * time.Second
	silence  = 5 * time.Second
	grace    = 2 * time.Second
)

// show puts a question to the person and waits for the answer. When ctx ends, so does the window.
//
// The window has the question in MGEM_QUESTION and writes lines to its file descriptor 3: a number
// every second as a sign of life, and its answer, in JSON as an object.
func show(ctx context.Context, q question) (answer, error) {
	text, err := json.Marshal(q)
	if err != nil {
		return answer{}, err
	}
	told, tells, err := os.Pipe()
	if err != nil {
		return answer{}, err
	}
	defer told.Close()
	ctx, end := context.WithCancelCause(ctx)
	defer end(nil)
	late := time.AfterFunc(patience, func() { end(errors.New("nobody has answered")) })
	defer late.Stop()
	hangs := time.AfterFunc(starting, func() { end(errors.New("the window hangs")) })
	defer hangs.Stop()

	said, heard := make(chan string), make(chan string, 1)
	go lines.Read(told, 4096, said)
	go func() {
		last := ""
		for line := range said {
			hangs.Reset(silence)
			if strings.HasPrefix(line, "{") {
				last = line
			}
		}
		heard <- last
	}()

	command := exec.CommandContext(ctx, window[0], window[1:]...)
	imports := "/usr/share/mgem/qml"
	if more := os.Getenv("QML_IMPORT_PATH"); more != "" {
		imports += ":" + more
	}
	// A window with a crash report would be one more to answer.
	command.Env = append(os.Environ(), "MGEM_QUESTION="+string(text), "QML_IMPORT_PATH="+imports, "QS_DISABLE_CRASH_HANDLER=1")
	command.Stdout, command.Stderr = os.Stderr, os.Stderr
	command.ExtraFiles = []*os.File{tells}
	err = portal.RunTied(ctx, command, grace)
	tells.Close()
	// What the window has started can have the pipe still.
	told.SetReadDeadline(time.Now().Add(time.Second))
	last := <-heard
	if err != nil {
		return answer{}, fmt.Errorf("the window: %w", err)
	}
	var given answer
	if err := json.Unmarshal([]byte(last), &given); err != nil {
		return answer{}, errors.New("the window has ended without an answer")
	}
	return given, nil
}
