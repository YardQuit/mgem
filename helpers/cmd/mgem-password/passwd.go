// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"errors"
	"io"
	"os"
	"os/exec"
	"syscall"
	"time"
)

var (
	// patience is how long passwd may be silent while it is at work. A server for accounts can be slow.
	patience = 60 * time.Second
	// unknownTime is how long the start of a line may wait for its end, before it counts as a question that is not known.
	unknownTime = 2 * time.Second
)

var (
	errGone   = errors.New("the window is gone")
	errSilent = errors.New("passwd says nothing, or asks something that is not known")
)

// program is passwd at work. It reads what is typed from a pipe, as it does not insist on a terminal.
type program struct {
	program *exec.Cmd
	to      io.WriteCloser
	from    *os.File
	// said gets what it says, and is closed at the end of that. ended says that nobody listens any longer.
	said  chan string
	ended chan struct{}
}

func start(path string) (*program, error) {
	from, its, err := os.Pipe()
	if err != nil {
		return nil, err
	}
	p := &program{program: exec.Command(path), from: from, said: make(chan string), ended: make(chan struct{})}
	// Its words are known in this language, and without a terminal nothing is asked past this program.
	// The folder of the session is where PAM finds a keyring that is opened with the same password.
	p.program.Env = []string{"LC_ALL=C", "PATH=/usr/bin", "XDG_RUNTIME_DIR=" + os.Getenv("XDG_RUNTIME_DIR")}
	p.program.SysProcAttr = &syscall.SysProcAttr{Setsid: true}
	p.program.Stdout, p.program.Stderr = its, its
	p.to, err = p.program.StdinPipe()
	if err == nil {
		err = p.program.Start()
	}
	its.Close()
	if err != nil {
		from.Close()
		return nil, err
	}
	go p.hear()
	return p, nil
}

func (p *program) hear() {
	defer close(p.said)
	buffer := make([]byte, 4096)
	for {
		n, err := p.from.Read(buffer)
		if err != nil {
			return
		}
		select {
		case p.said <- string(buffer[:n]):
		case <-p.ended:
			return
		}
	}
}

// listen returns what passwd says next, io.EOF when it says nothing more, or errGone when the window is gone. When it is
// finishing it has all it needs and may be writing the password, so it is waited for, whatever happens to the window. The
// question is what kindOf makes of what it has said so far.
func (p *program) listen(gone <-chan struct{}, question string, finishing bool) (string, error) {
	limit := time.NewTimer(patience)
	if question == "unknown" {
		limit.Reset(unknownTime)
	} else if finishing {
		limit.Stop()
	}
	defer limit.Stop()
	if finishing {
		gone = nil
	}
	select {
	case more, there := <-p.said:
		if !there {
			return "", io.EOF
		}
		return more, nil
	case <-gone:
		return "", errGone
	case <-limit.C:
		return "", errSilent
	}
}

// send gives passwd an answer, which is in a room with a place more than it has bytes.
func (p *program) send(room []byte, length int) {
	room[length] = '\n'
	p.to.Write(room[:length+1])
	room[length] = 0
}

// end ends passwd if it has not ended yet. It has the rights of root, but was started by the person, who may do that.
func (p *program) end() {
	close(p.ended)
	p.program.Process.Kill()
	p.program.Wait()
	p.to.Close()
	p.from.Close()
}
