// SPDX-License-Identifier: GPL-3.0-or-later

// Command mgem-prompt draws a prompt for Bash. These are its uses:
//
//	mgem-prompt prompt STATUS MILLISECONDS STATE
//		prints one line with what the next call is to be given as STATE, and after it the prompt, or nothing
//		when the prompt is switched off. STATUS is how the last command went and MILLISECONDS how long it
//		took, empty when none was run. The line of the history comes on the standard input when it is new.
//	mgem-prompt preview
//		reads settings, as the settings file has them, and prints as JSON how the prompt would look.
//	mgem-prompt toolboxes [on|off]
//		tells as JSON whether ~/.bashrc loads the prompt in containers, after changing that if asked to.
//	mgem-prompt install [--yes]
//		puts the prompt into the home folder, for a computer without MGEM: itself, the file that Bash reads and a
//		line in ~/.bashrc. It shows all that and asks first.
//	mgem-prompt remove
//		takes away what "install" has put there.
//	mgem-prompt send COMPUTER [--remove] [--yes]
//		does the one or the other on another computer, by the person's own ssh.
//	mgem-prompt carry put|remove COMPUTER WORD...
//		is "send" for a window, run by mgem-put-key, which has asked the person for what ssh needs.
//	mgem-prompt receive
//		is what "send" runs there.
//
// The prompt is drawn in folders that are not trusted, so nothing that a folder holds is run. It ends within about
// two seconds also where a disk does not answer, and C-c ends it at once.
package main

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"os"
	"os/signal"
	"runtime"
	"strconv"
	"syscall"
	"time"
)

// How much is read of what comes on the standard input.
const maxInput = 1 << 20

const usage = `usage: mgem-prompt install [--yes]
       mgem-prompt remove
       mgem-prompt send COMPUTER [--remove] [--yes]
       mgem-prompt toolboxes [on|off]
       mgem-prompt preview
       mgem-prompt prompt STATUS MILLISECONDS STATE`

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
			if err != errTold {
				fmt.Fprintln(os.Stderr, err)
			}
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
	case len(arguments) == 1 && arguments[0] == "install":
		return install(untilStopped(), &person{in: in, out: out}, nil)
	case len(arguments) == 2 && arguments[0] == "install" && arguments[1] == "--yes":
		return install(untilStopped(), &person{in: in, out: out, yes: true}, nil)
	case len(arguments) == 1 && arguments[0] == "remove":
		untilStopped()
		return remove(&person{in: in, out: out})
	case len(arguments) >= 1 && arguments[0] == "send":
		return send(untilStopped(), arguments[1:], &person{in: in, out: out})
	case len(arguments) >= 4 && arguments[0] == "carry" && (arguments[1] == "put" || arguments[1] == "remove"):
		return carry(untilStopped(), arguments[1:], in, out)
	case len(arguments) == 1 && arguments[0] == "receive":
		return receive(untilStopped(), in, out)
	}
	return errors.New(usage)
}

var errStopped = errors.New("stopped")

// untilStopped returns a context that ends when the person or the system stops the program. From then on nothing ends
// it half way: what it is doing is finished or taken back. That goes for an output that nobody reads any more, too.
func untilStopped() context.Context {
	stopping, stop := context.WithCancelCause(context.Background())
	signals := make(chan os.Signal, 1)
	signal.Notify(signals, syscall.SIGINT, syscall.SIGTERM, syscall.SIGHUP)
	signal.Notify(make(chan os.Signal, 1), syscall.SIGPIPE)
	go func() {
		<-signals
		stop(errStopped)
	}()
	return stopping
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
