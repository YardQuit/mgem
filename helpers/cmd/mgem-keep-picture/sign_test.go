// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"bufio"
	"net"
	"os"
	"testing"
	"time"
)

// listening is a bar: it listens as mgem-shell does, and gives the connections that come and the lines on them.
func listening(t *testing.T, path string) (net.Listener, chan net.Conn, chan string) {
	t.Helper()
	os.Remove(path)
	listener, err := net.Listen("unix", path)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { listener.Close() })
	conns, lines := make(chan net.Conn, 9), make(chan string, 99)
	go func() {
		for {
			conn, err := listener.Accept()
			if err != nil {
				return
			}
			conns <- conn
			go func() {
				for in := bufio.NewScanner(conn); in.Scan(); {
					lines <- in.Text()
				}
			}()
		}
	}()
	return listener, conns, lines
}

// becomes waits a little until something holds.
func becomes(t *testing.T, what string, holds func() bool) {
	t.Helper()
	for range 100 {
		if holds() {
			return
		}
		time.Sleep(10 * time.Millisecond)
	}
	t.Error("not in time:", what)
}

func TestSign(t *testing.T) {
	t.Setenv("XDG_RUNTIME_DIR", t.TempDir())
	t.Setenv("WAYLAND_DISPLAY", "wayland-9")
	s := newSign()
	defer s.close()
	s.show("recording 0")
	if s.isSeen() {
		t.Fatal("seen without a bar")
	}
	listener, conns, lines := listening(t, s.path)
	s.show("recording 1")
	if line := <-lines; line != "recording 1" {
		t.Error(line)
	}
	if s.isSeen() {
		t.Error("seen before there is an answer")
	}
	first := <-conns
	first.Write([]byte("seen\n"))
	becomes(t, "it is seen", s.isSeen)
	// The same is not said again within a second, and something else at once.
	s.show("recording 1")
	s.show("paused 1")
	if line := <-lines; line != "paused 1" {
		t.Error(line)
	}
	first.Write([]byte("something\nstop\nstop\nstop\n"))
	becomes(t, "a press", func() bool { return len(s.pressed) == 1 })

	// mgem-shell is started again.
	listener.Close()
	first.Close()
	becomes(t, "it is seen no more", func() bool { return !s.isSeen() })
	_, conns, lines = listening(t, s.path)
	s.show("paused 1")
	if line := <-lines; line != "paused 1" {
		t.Error("the new one is told", line)
	}
	if s.isSeen() {
		t.Error("the answer of the old one counts for the new one")
	}
	(<-conns).Write([]byte("seen\n"))
	becomes(t, "it is seen again", s.isSeen)

	// One that hangs reads nothing, and must not make the recording wait.
	s.lock.Lock()
	s.seen = time.Now().Add(-answersIn)
	s.lock.Unlock()
	if s.isSeen() {
		t.Error("an old answer counts")
	}
}

func TestSignOfOneThatHangs(t *testing.T) {
	t.Setenv("XDG_RUNTIME_DIR", t.TempDir())
	t.Setenv("WAYLAND_DISPLAY", "wayland-9")
	s := newSign()
	defer s.close()
	listener, err := net.Listen("unix", s.path)
	if err != nil {
		t.Fatal(err)
	}
	defer listener.Close()
	begun := time.Now()
	for n := range 300 {
		s.show(string(make([]byte, 1000)) + string(rune('a'+n%20)))
		if time.Since(begun) > 5*time.Second {
			t.Fatal("it waits for the bar")
		}
	}
}
