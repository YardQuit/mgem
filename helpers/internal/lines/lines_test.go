// SPDX-License-Identifier: GPL-3.0-or-later

package lines

import (
	"fmt"
	"io"
	"slices"
	"strings"
	"testing"
	"time"
)

func TestOnlyWholeLines(t *testing.T) {
	for input, want := range map[string][]string{
		"1 yes\n2 no\n":                         {"1 yes", "2 no"},
		"1 yes":                                 nil,
		"1 a\n2 b":                              {"1 a"},
		strings.Repeat("x", 1000) + "\n1 yes\n": nil,
	} {
		lines := make(chan string)
		go Read(strings.NewReader(input), 256, lines)
		var got []string
		for line := range lines {
			got = append(got, line)
		}
		if !slices.Equal(got, want) {
			t.Errorf("%.20q: %q", input, got)
		}
	}
}

// late takes nothing until it is opened, and then passes each line on.
type late struct {
	open  chan struct{}
	lines chan string
}

func (l late) Write(p []byte) (int, error) {
	<-l.open
	l.lines <- string(p)
	return len(p), nil
}

// heard writes count numbered lines to a window that reads only afterwards, and returns what
// it then gets, up to the last one.
func heard(t *testing.T, count int) []string {
	window := late{make(chan struct{}), make(chan string, count)}
	out := Unblocked(window)
	for i := range count {
		fmt.Fprint(out, i)
	}
	close(window.open)
	var got []string
	for {
		select {
		case line := <-window.lines:
			got = append(got, line)
			if line == fmt.Sprint(count-1) {
				return got
			}
		case <-time.After(3 * time.Second):
			t.Fatalf("the last line never came, only %q", got)
		}
	}
}

func TestLinesWaitForASlowWindow(t *testing.T) {
	if got := heard(t, 10); len(got) != 10 {
		t.Errorf("got %q", got)
	}
}

// heard fails by itself when the newest line is not among those that are kept.
func TestTheNewestLineIsKept(t *testing.T) {
	if got := heard(t, 100); len(got) > 20 {
		t.Errorf("%d lines were kept", len(got))
	}
}

func TestAWindowThatDoesNotRead(t *testing.T) {
	_, never := io.Pipe()
	out := Unblocked(never)
	done := make(chan struct{})
	go func() {
		defer close(done)
		for range 100 {
			out.Write([]byte("a line\n"))
		}
	}()
	select {
	case <-done:
	case <-time.After(3 * time.Second):
		t.Fatal("writing blocks")
	}
}
