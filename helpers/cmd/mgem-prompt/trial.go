// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"context"
	"errors"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"syscall"
	"time"
)

// What a trial of Bash finds.
const (
	trialShown   = "shown"   // MGEM's prompt
	trialOwn     = "own"     // one of the person's own
	trialSilent  = "silent"  // the system's, as the program draws none
	trialAbsent  = "absent"  // the system's, as the prompt is not loaded
	trialUnknown = "unknown" // Bash did not come to a prompt
)

// trialText is run by an interactive Bash once it has read its files. It loads the prompt from the file in $1, if one
// is given, does what Bash does before its first prompt, and prints what PS1 is then.
const trialText = `unset HISTFILE
[ -z "$1" ] || . "$1"
for _mgem_trial in "${PROMPT_COMMAND[@]}"; do eval "$_mgem_trial"; done > /dev/null
if [[ ${PS1-} == *'${_mgem_prompt-}'* && ${_mgem_prompt-} ]]; then _mgem_trial=shown
elif ! declare -F _mgem_prompt_command > /dev/null; then _mgem_trial=absent
elif [[ ${PROMPT_COMMAND[*]-} == *_mgem_prompt_command* && -z ${_mgem_prompt-} ]]; then _mgem_trial=silent
else _mgem_trial=own; fi
printf '\n%s\n' "MGEM-TRIAL $_mgem_trial"`

// A ~/.bashrc that waits for something is not waited for longer than this.
var trialTime = 10 * time.Second

// try starts a Bash as a new terminal does, or as a login does, and returns what prompt it has. The person's own files
// are read as they are at each start of Bash. It has no terminal, so nothing there can ask or draw.
func try(stopping context.Context, bash string, login bool, script string) string {
	limited, cancel := context.WithTimeout(stopping, trialTime)
	defer cancel()
	arguments := []string{"-i", "-c", trialText, "bash", script}
	if login {
		arguments = append([]string{"-l"}, arguments...)
	}
	command := exec.CommandContext(limited, bash, arguments...)
	command.Dir = os.Getenv("HOME")
	command.Env = append(os.Environ(), "TERM=xterm-256color")
	// A session of its own: an interactive Bash would take the terminal from whoever asks here.
	command.SysProcAttr = &syscall.SysProcAttr{Setsid: true}
	command.WaitDelay = time.Second
	said := &ending{}
	command.Stdout = said
	command.Run()
	if command.Process != nil {
		// What the files have started in the background would stay after each trial. One in a session of its own does.
		syscall.Kill(-command.Process.Pid, syscall.SIGKILL)
	}
	for line := range strings.Lines(string(*said)) {
		if found, ok := strings.CutPrefix(line, "MGEM-TRIAL "); ok {
			return strings.TrimSpace(found)
		}
	}
	return trialUnknown
}

// ending keeps the last part of what is written to it.
type ending []byte

func (e *ending) Write(data []byte) (int, error) {
	const most = 4096
	*e = append(*e, data...)
	if len(*e) > most {
		*e = append((*e)[:0], (*e)[len(*e)-most:]...)
	}
	return len(data), nil
}

// tryBefore finds what prompt a new terminal would have with MGEM's installed, before anything is put into the home
// folder.
func tryBefore(stopping context.Context, bash string) string {
	folder, err := os.MkdirTemp("", "mgem-prompt-")
	if err != nil {
		return trialUnknown
	}
	defer os.RemoveAll(folder)
	self, err := os.Executable()
	if err != nil {
		return trialUnknown
	}
	script := filepath.Join(folder, scriptPath)
	if os.MkdirAll(filepath.Dir(script), 0o700) != nil || os.WriteFile(script, bashFile, 0o600) != nil ||
		os.MkdirAll(filepath.Dir(filepath.Join(folder, programPath)), 0o700) != nil ||
		os.Symlink(self, filepath.Join(folder, programPath)) != nil {
		return trialUnknown
	}
	return try(stopping, bash, false, script)
}

// newEnough returns why the prompt cannot work in this Bash, or nil.
func newEnough(stopping context.Context, bash string) error {
	if bash == "" {
		return errors.New("there is no Bash on this computer, and the prompt is for Bash alone")
	}
	limited, cancel := context.WithTimeout(stopping, trialTime)
	defer cancel()
	command := exec.CommandContext(limited, bash, "--norc", "--noprofile", "-c",
		`echo "${BASH_VERSINFO[0]} ${BASH_VERSINFO[1]}"`)
	command.Env = []string{"LC_ALL=C"}
	said, err := command.Output()
	var major, minor int
	if _, scanned := fmt.Sscan(string(said), &major, &minor); err != nil || scanned != nil {
		return errors.New(bash + " does not say which version it is")
	}
	if major*100+minor < 501 {
		return fmt.Errorf("Bash %d.%d is too old: the prompt needs 5.1 or newer", major, minor)
	}
	return nil
}
