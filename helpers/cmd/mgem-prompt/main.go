// SPDX-License-Identifier: GPL-3.0-or-later

// Command mgem-prompt draws a prompt for Bash. It has three uses:
//
//	mgem-prompt prompt STATUS MILLISECONDS SUDO
//		prints one line with how long sudo's tag is to stay, and after it the prompt, or nothing when
//		the prompt is switched off. STATUS is how the last command went and MILLISECONDS how long it
//		took, empty when none was run. SUDO is the first line that was printed last time. The line of
//		the history comes on the standard input when a command was run.
//	mgem-prompt preview
//		reads settings, as the settings file has them, and prints as JSON how the prompt would look.
//	mgem-prompt toolboxes [on|off]
//		tells as JSON whether ~/.bashrc loads the prompt in containers, after changing that if asked to.
//
// The prompt is drawn in folders that are not trusted, so nothing that a folder holds is run.
package main

import (
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"os"
	"strconv"
	"time"
)

// How much is read of what comes on the standard input.
const maxInput = 1 << 20

const usage = "usage: mgem-prompt prompt STATUS MILLISECONDS SUDO | preview | toolboxes [on|off]"

func main() {
	if err := run(os.Args[1:], os.Stdin, os.Stdout); err != nil {
		fmt.Fprintln(os.Stderr, err)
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

// drawPrompt takes the status, the milliseconds and what is known of sudo, as the usage names them.
func drawPrompt(arguments []string, history []byte, out io.Writer) {
	s := loadSettings()
	status, _ := strconv.Atoi(arguments[0])
	took, _ := strconv.ParseInt(arguments[1], 10, 64)
	until, _ := strconv.ParseInt(arguments[2], 10, 64)
	if !s.on {
		fmt.Fprintf(out, "%d\n", until)
		return
	}
	f := gather(s, string(history), until, time.Now())
	f.status, f.took = status, time.Duration(took)*time.Millisecond
	fmt.Fprintf(out, "%d\n%s", f.sudoUntil, terminal(layout(s, f)))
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
