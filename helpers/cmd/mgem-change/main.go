// SPDX-License-Identifier: GPL-3.0-or-later

// Command mgem-change calls methods of the system's services, one after the other, and ends. A window starts one for
// each change. polkit can remember an administrator's password for the process that asked, so that process must do
// nothing but what the password was given for, and be gone afterwards. Several calls in one change ask once.
//
// The calls are in the variable MGEM_CALLS, a list in JSON. It is there from the start, so there is no input that
// another program of the person could write to, and other accounts cannot see it, as they can the arguments of a
// command. It holds no password and no key all the same. MGEM_WINDOW is the number of the process that starts this one.
// Each call is an object:
//
//	service    the name of the service on the bus
//	path       the object
//	from       instead of path: which call of the list, counted from 0, answered with the path
//	interface  the interface, and method, the method of it
//	signature  the types of the arguments, as D-Bus writes them
//	arguments  the arguments, as dbus.Arguments takes them
//	fine       how the text of an error can begin that is no failure, such as that it is so already. May be left out.
//	           Such a call has an empty result
//	limit      how many seconds the service has to answer
//
// For each call that was made it prints a line, an object with the "result", a list, or an "error" with its "name" and
// "message". The first that fails is the last one made. When the list cannot be understood none is made.
//
// From the moment that the program is executed no other one of the person can read its memory or its environment. The
// kernel sees to that where the person may run the program's file but not read it, as the package installs it. Before
// that moment the process is a copy of the window, as open as the window is: a program that can change the one can
// change the other. A debugger that was attached by then stays, so with one on it nothing is done. That makes it harder
// and is no proof. The process ends with its window, also while a password is asked for.
package main

import (
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net"
	"os"
	"slices"
	"strconv"
	"strings"
	"syscall"
	"time"

	"mgem/helpers/internal/dbus"
	"mgem/helpers/internal/typed"
)

const callsName, windowName = "MGEM_CALLS", "MGEM_WINDOW"

// call is one of the calls, and body its arguments as they are sent.
type call struct {
	Service, Path, Interface, Method, Signature string

	From      *int
	Arguments []any
	Fine      []string
	Limit     int

	body []any
}

// answer is what is told of a call.
type answer struct {
	Result []any    `json:"result,omitzero"`
	Error  *failure `json:"error,omitempty"`
}

type failure struct {
	Name    string `json:"name"`
	Message string `json:"message"`
}

func main() {
	if err := run(os.Getenv(callsName), os.Getenv(windowName), os.Stdout); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}

func run(text, window string, out io.Writer) error {
	say := json.NewEncoder(out)
	if err := alone(window); err != nil {
		say.Encode(answer{Error: failureOf(err)})
		return err
	}
	calls, err := understood(text)
	if err != nil {
		say.Encode(answer{Error: &failure{Message: "The request was not understood"}})
		return err
	}
	bus, err := dbus.System()
	if err != nil {
		say.Encode(answer{Error: failureOf(err)})
		return err
	}
	defer bus.Close()
	return do(bus, calls, say.Encode)
}

// alone closes the process to others and has it end with its window, whose number is given. It returns an error when
// the window is gone already or a debugger is attached.
func alone(window string) error {
	if err := typed.CloseMemory(); err != nil {
		return err
	}
	_, _, failed := syscall.RawSyscall(syscall.SYS_PRCTL, syscall.PR_SET_PDEATHSIG, uintptr(syscall.SIGTERM), 0)
	if failed != 0 {
		return fmt.Errorf("ending with the window: %w", failed)
	}
	// The kernel tells only of a parent that ends from now on. One that ended before has been replaced by another.
	if strconv.Itoa(os.Getppid()) != window {
		return errors.New("The window that this was for is gone")
	}
	status, err := os.ReadFile("/proc/self/status")
	if err != nil {
		return err
	}
	return untraced(string(status))
}

// untraced returns an error unless a text such as that of /proc/self/status says that no debugger is attached.
func untraced(status string) error {
	for line := range strings.Lines(status) {
		if tracer, found := strings.CutPrefix(line, "TracerPid:"); found && strings.TrimSpace(tracer) == "0" {
			return nil
		}
	}
	return errors.New("Another program may be looking into this change, such as a debugger. Nothing was changed")
}

// understood returns the calls in a text, once all of them can be sent.
func understood(text string) ([]call, error) {
	in := json.NewDecoder(strings.NewReader(text))
	in.UseNumber()
	in.DisallowUnknownFields()
	var calls []call
	if err := in.Decode(&calls); err != nil {
		return nil, fmt.Errorf("%s: %w", callsName, err)
	}
	if in.More() || len(calls) == 0 {
		return nil, errors.New(callsName + " is not one list of calls")
	}
	for at := range calls {
		one := &calls[at]
		body, err := dbus.Arguments(one.Signature, one.Arguments)
		if err != nil {
			return nil, fmt.Errorf("call %d: %w", at, err)
		}
		one.body = body
		if one.From == nil && !dbus.ObjectPath(one.Path).Valid() || one.From != nil && (*one.From < 0 || *one.From >= at) {
			return nil, fmt.Errorf("call %d has no object", at)
		}
		if one.Limit <= 0 {
			return nil, fmt.Errorf("call %d has no limit", at)
		}
	}
	return calls, nil
}

// do makes the calls and tells what came of each, until one fails.
func do(bus *dbus.Conn, calls []call, say func(any) error) error {
	// What each answered with as its first value, if that is a path.
	var paths []dbus.ObjectPath
	for _, one := range calls {
		path := dbus.ObjectPath(one.Path)
		if one.From != nil {
			path = paths[*one.From]
		}
		result, err := one.make(bus, path)
		failed := failureOf(err)
		if failed != nil && one.isFine(failed.Message) {
			failed, result = nil, []any{}
		}
		if err := say(answer{Result: result, Error: failed}); err != nil || failed != nil {
			return err
		}
		var first dbus.ObjectPath
		if len(result) > 0 {
			first, _ = result[0].(dbus.ObjectPath)
		}
		paths = append(paths, first)
	}
	return nil
}

// make makes a call to an object and returns what it is answered with.
func (c *call) make(bus *dbus.Conn, path dbus.ObjectPath) ([]any, error) {
	if !path.Valid() {
		return nil, errors.New("The service did not say where that is")
	}
	bus.Patience = time.Duration(c.Limit) * time.Second
	owner, err := bus.Owner(c.Service)
	if err != nil {
		return nil, err
	}
	reply, err := bus.Request(&dbus.Message{
		Flags: dbus.MayAsk, Destination: owner, Path: path, Interface: c.Interface, Member: c.Method, Body: c.body,
	})
	if err != nil {
		return nil, err
	}
	return reply.Plain()
}

// isFine reports whether an error that says this is no failure.
func (c *call) isFine(message string) bool {
	return slices.ContainsFunc(c.Fine, func(start string) bool { return strings.HasPrefix(message, start) })
}

// failureOf returns what is told of an error, by the name that it has on the bus, or nil for none.
func failureOf(err error) *failure {
	var refusal *dbus.Refusal
	var late net.Error
	switch {
	case err == nil:
		return nil
	case errors.As(err, &refusal):
		return &failure{refusal.Name, refusal.Text}
	case errors.As(err, &late) && late.Timeout():
		return &failure{"org.freedesktop.DBus.Error.NoReply", "The service did not answer in time"}
	}
	return &failure{"", err.Error()}
}
