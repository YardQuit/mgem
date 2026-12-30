// SPDX-License-Identifier: GPL-3.0-or-later

// Package lines is how a helper speaks with the window that started it: a line at a time on
// its standard input and output.
package lines

import (
	"bufio"
	"bytes"
	"io"
)

// queue takes lines for a writer that may not read them, and never makes its caller wait.
type queue chan []byte

// Unblocked returns a writer that passes on to out in the background. When out has stopped
// reading and many lines wait, the oldest is dropped, so a program says again what still
// counts. One goroutine at a time may write to it, a whole line with each Write.
func Unblocked(out io.Writer) io.Writer {
	q := make(queue, 16)
	go func() {
		for line := range q {
			out.Write(line)
		}
	}()
	return q
}

func (q queue) Write(line []byte) (int, error) {
	kept := bytes.Clone(line)
	for {
		select {
		case q <- kept:
			return len(line), nil
		default:
		}
		// Full. What waits longest makes room, unless it has just been taken.
		select {
		case <-q:
		default:
		}
	}
}

// Read sends each whole line of the input to the channel, and closes that at the end of the
// input or at a line that is longer than size with its end.
func Read(in io.Reader, size int, to chan<- string) {
	defer close(to)
	reader := bufio.NewReaderSize(in, size)
	for {
		line, err := reader.ReadSlice('\n')
		if err != nil {
			return
		}
		to <- string(line[:len(line)-1])
	}
}
