// SPDX-License-Identifier: GPL-3.0-or-later

// Command mgem-prompt draws a prompt for Bash. It has three uses:
//
//	mgem-prompt prompt STATUS MILLISECONDS STATE
//		prints one line with what the next call is to be given as STATE, and after it the prompt, or nothing
//		when the prompt is switched off. STATUS is how the last command went and MILLISECONDS how long it
//		took, empty when none was run. The line of the history comes on the standard input when it is new.
//	mgem-prompt preview
//		reads settings, as the settings file has them, and prints as JSON how the prompt would look.
//	mgem-prompt toolboxes [on|off]
//		tells as JSON whether ~/.bashrc loads the prompt in containers, after changing that if asked to.
//
// The prompt is drawn in folders that are not trusted, so nothing that a folder holds is run. It ends within about
// two seconds also where a disk does not answer, and C-c ends it at once.
package main

import (
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"os"
	"runtime"
	"strconv"
	"time"
)

// How much is read of what comes on the standard input.
const maxInput = 1 << 20

const usage = "usage: mgem-prompt prompt STATUS MILLISECONDS STATE | preview | toolboxes [on|off]"

// The terminal's signals go to the first thread. It stays free to take them, so that C-c ends the program also
// when another thread waits for a disk that does not answer.
func init() { runtime.LockOSThread() }

func main() {
	done := make(chan error, 1)
	go func() { done <- run(os.Args[1:], os.Stdin, os.Stdout) }()
	// The prompt has to come, whatever hangs.
	var limit <-chan time.Time
	if len(os.Args) > 1 && os.Args[1] == "prompt" {
		limit = time.After(wholeTime)
	}
	select {
	case err := <-done:
		if err != nil {
			fmt.Fprintln(os.Stderr, err)
			os.Exit(1)
		}
	case <-limit:
		os.Exit(1)
	}
}

// run does what the arguments ask for, as the usage has them.
func run(arguments []string, in io.Reader, out io.Writer) error {
	switch {
	case len(arguments) == 4 && arguments[0] == "prompt":
		drawPrompt(arguments[1:], readInput(in), out)
		return nil
	case len(arguments) == 1 && arguments[0] == "preview":
		return preview(parseSettings(readInput(in)), out)
	case len(arguments) >= 1 && len(arguments) <= 2 && arguments[0] == "toolboxes":
		return toolboxes(arguments[1:], out)
	}
	return errors.New(usage)
}

// readInput returns the start of what comes, and reads the rest so that whoever writes it can finish.
func readInput(in io.Reader) []byte {
	text, _ := io.ReadAll(io.LimitReader(in, maxInput))
	io.Copy(io.Discard, in)
	return text
}

// drawPrompt takes the status, the milliseconds and the state, as the usage names them.
func drawPrompt(arguments []string, history []byte, out io.Writer) {
	s, ok := within(diskTime, loadSettings)
	if !ok {
		s = defaults()
	}
	status, _ := strconv.Atoi(arguments[0])
	took, _ := strconv.ParseInt(arguments[1], 10, 64)
	was := parseCarried(arguments[2])
	if !s.on {
		fmt.Fprintln(out, was)
		return
	}
	f := gather(s, string(history), &was)
	f.status, f.took = status, time.Duration(took)*time.Millisecond
	fmt.Fprintf(out, "%s\n%s", was, terminal(layout(s, f)))
}

// preview prints the prompt that these settings give in a made-up place: {"lines": [[{"text", "colour", "bold"}]]},
// with no lines when the prompt is off.
func preview(s settings, out io.Writer) error {
	lines := []line{}
	if s.on {
		lines = layout(s, madeUp(s))
	}
	return json.NewEncoder(out).Encode(map[string]any{"lines": lines})
}
