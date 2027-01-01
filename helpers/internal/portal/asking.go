// SPDX-License-Identifier: GPL-3.0-or-later

// What the parts share that ask the person something for a program.

package portal

import (
	"context"
	"os/exec"
	"runtime"
	"strings"
	"syscall"
	"time"
)

// Called returns what a program is called where the person sees it. Its ID tells more than the name
// that it gives itself, but a program outside of a sandbox can choose that too.
func Called(id string) string {
	strange := func(r rune) bool {
		return !strings.ContainsRune("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789.-_", r)
	}
	if id == "" || len(id) > 255 || strings.ContainsFunc(id, strange) {
		return "A program"
	}
	return id
}

// Pause keeps programs from asking the person again and again. After each question that came to
// nothing, however it ended, no other is put for a time that is four times as long as the last:
// 1 s, 4 s, 16 s and so on, and at most Longest. Questions that are answered in between change nothing.
type Pause struct {
	Longest time.Duration

	last  time.Duration
	until time.Time
}

// Left returns how long nothing may be asked yet, or 0.
func (p *Pause) Left(now time.Time) time.Duration { return max(0, p.until.Sub(now)) }

// Over reports whether the last one ended so long ago, twice Longest, that the next is the first again.
func (p *Pause) Over(now time.Time) bool { return now.Sub(p.until) > 2*p.Longest }

// Lengthen begins the next pause.
func (p *Pause) Lengthen(now time.Time) {
	if p.Over(now) {
		p.last = 0
	}
	p.last = min(max(time.Second, 4*p.last), p.Longest)
	p.until = now.Add(p.last)
}

// RunTied runs a command that was made with exec.CommandContext and ctx, which shows the person
// something. When ctx ends, the command is told to end, and is killed after grace with all that it has
// started; why ctx ended is the error then. The command is told to end also when this program is killed.
func RunTied(ctx context.Context, command *exec.Cmd, grace time.Duration) error {
	// The kernel tells the command when the thread that has started it ends, which is to be when this program does.
	runtime.LockOSThread()
	defer runtime.UnlockOSThread()
	command.SysProcAttr = &syscall.SysProcAttr{Setpgid: true, Pdeathsig: syscall.SIGTERM}
	command.Cancel = func() error { return command.Process.Signal(syscall.SIGTERM) }
	command.WaitDelay = grace
	err := command.Run()
	if ctx.Err() == nil {
		return err
	}
	if command.Process != nil {
		// What it could not end itself.
		syscall.Kill(-command.Process.Pid, syscall.SIGKILL)
	}
	return context.Cause(ctx)
}
