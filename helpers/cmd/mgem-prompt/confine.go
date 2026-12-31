// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"debug/elf"
	"io"
	"os"
	"runtime"
	"strings"
	"syscall"
	"unsafe"
)

// Landlock's calls and words, which the syscall package lacks. The numbers are the same on every architecture.
const (
	sysLandlockCreateRuleset = 444
	sysLandlockAddRule       = 445
	sysLandlockRestrictSelf  = 446

	landlockExecute     = 1
	landlockPathBeneath = 1
	prSetNoNewPrivs     = 38
	openPathOnly        = 0x200000 // O_PATH
)

// confined calls run on a thread of its own, from which no program but the one at path can be executed, and so
// neither from what is started there. It reports false when the kernel cannot do that, and run is called all the
// same. The thread ends with run.
func confined(path string, run func()) bool {
	done := make(chan bool)
	go func() {
		// Never unlocked: a thread that is restricted is not to be used again.
		runtime.LockOSThread()
		held := restrict(path)
		run()
		done <- held
	}()
	return <-done
}

// restrict allows the calling thread to execute the program at path, and the loader that it names, and nothing else.
func restrict(path string) bool {
	rights := uint64(landlockExecute)
	ruleset, _, errno := syscall.Syscall(sysLandlockCreateRuleset, uintptr(unsafe.Pointer(&rights)),
		unsafe.Sizeof(rights), 0)
	if errno != 0 {
		return false
	}
	defer syscall.Close(int(ruleset))
	for _, allowed := range []string{path, loader(path)} {
		if allowed == "" {
			continue
		}
		file, err := os.OpenFile(allowed, openPathOnly, 0)
		if err != nil {
			return false
		}
		// The kernel reads the first twelve bytes, which is all there is of it.
		rule := struct {
			access uint64
			parent int32
		}{landlockExecute, int32(file.Fd())}
		_, _, errno = syscall.Syscall6(sysLandlockAddRule, ruleset, landlockPathBeneath,
			uintptr(unsafe.Pointer(&rule)), 0, 0, 0)
		file.Close()
		if errno != 0 {
			return false
		}
	}
	if _, _, errno = syscall.Syscall(syscall.SYS_PRCTL, prSetNoNewPrivs, 1, 0); errno != 0 {
		return false
	}
	_, _, errno = syscall.Syscall(sysLandlockRestrictSelf, ruleset, 0, 0)
	return errno == 0
}

// loader returns the program that the one at path names to load it, or an empty text.
func loader(path string) string {
	file, err := elf.Open(path)
	if err != nil {
		return ""
	}
	defer file.Close()
	for _, part := range file.Progs {
		if part.Type == elf.PT_INTERP {
			name, _ := io.ReadAll(io.LimitReader(part.Open(), 4096))
			return strings.TrimRight(string(name), "\x00")
		}
	}
	return ""
}
