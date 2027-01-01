// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"bytes"
	"context"
	"errors"
	"fmt"
	"os"
	"os/exec"
	"runtime"
	"strings"
	"syscall"
	"time"
)

var (
	// errLeft says that the person did not want it.
	errLeft = errors.New("the person has left it")
	// errTaken says that something else is being taken, so that nothing was shown.
	errTaken = errors.New("something else is being taken already")
)

// codeTaken is what mgem-screenshot ends with then.
const codeTaken = 75

// How long mgem-screenshot may take, which ends by itself after five minutes of choosing, and how
// long it may take to end when it is told to. A test shortens them.
var (
	patience = 6 * time.Minute
	grace    = 3 * time.Second
)

// shoot has mgem-screenshot take "screen", "window", "part" or "colour" for the program that is
// called so, and returns the path of the picture, which is in the folder, or the colour as #rrggbb.
// It is errLeft when the person did not want it, and errTaken when it is not its turn. When ctx ends,
// mgem-screenshot and all that it has started end too.
func shoot(ctx context.Context, what, asker, folder string) (string, error) {
	limited, cancel := context.WithTimeoutCause(ctx, patience, errors.New("mgem-screenshot hangs"))
	defer cancel()
	// The kernel tells mgem-screenshot when the thread that has started it ends, which is to be when this program does.
	runtime.LockOSThread()
	defer runtime.UnlockOSThread()
	command := exec.CommandContext(limited, "mgem-screenshot", what)
	command.Env = append(os.Environ(), "MGEM_HOLD="+folder, "MGEM_FOR="+asker)
	var said bytes.Buffer
	command.Stdout, command.Stderr = &said, os.Stderr
	command.SysProcAttr = &syscall.SysProcAttr{Setpgid: true, Pdeathsig: syscall.SIGTERM}
	command.Cancel = func() error { return command.Process.Signal(syscall.SIGTERM) }
	command.WaitDelay = grace
	err := command.Run()
	if limited.Err() != nil {
		if command.Process != nil {
			// What it could not end itself.
			syscall.Kill(-command.Process.Pid, syscall.SIGKILL)
		}
		return "", context.Cause(limited)
	}
	if command.ProcessState != nil && command.ProcessState.ExitCode() == codeTaken {
		return "", errTaken
	}
	if err != nil {
		return "", fmt.Errorf("mgem-screenshot: %w", err)
	}
	got, why, _ := strings.Cut(strings.TrimSuffix(said.String(), "\n"), "\n")
	switch {
	case got != "":
		return got, nil
	case why != "":
		return "", errors.New(why)
	}
	return "", errLeft
}
