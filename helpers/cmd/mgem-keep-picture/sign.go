// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"bufio"
	"io"
	"net"
	"os"
	"path/filepath"
	"sync"
	"time"
)

// sign is what the menu bar shows of a recording. mgem-shell listens for it: a line is sent each second and
// when something changes, such as "recording 12", with the seconds, "paused 12" or "saving 12". It answers
// each with "seen", and sends "stop" when its button is pressed. When the connection ends, the bar shows
// nothing any longer.
type sign struct {
	path string
	// pressed has something in it after the button was pressed.
	pressed chan struct{}

	lock sync.Mutex
	conn net.Conn
	// said is the newest line, sent when it was sent, and seen when an answer came.
	said       string
	sent, seen time.Time
}

// answersIn is how long mgem-shell may take for an answer. After that nobody knows what the bar shows.
const answersIn = 3 * time.Second

func newSign() *sign {
	return &sign{path: filepath.Join(os.Getenv("XDG_RUNTIME_DIR"), "mgem-recording-"+os.Getenv("WAYLAND_DISPLAY")),
		pressed: make(chan struct{}, 1)}
}

// show has the bar show this line. mgem-shell may have been started again since the last one.
func (s *sign) show(line string) {
	s.lock.Lock()
	defer s.lock.Unlock()
	now := time.Now()
	if s.conn == nil {
		conn, err := net.DialTimeout("unix", s.path, time.Second)
		if err != nil {
			return
		}
		s.conn, s.said = conn, ""
		go s.listen(conn)
	}
	if line == s.said && now.Sub(s.sent) < time.Second {
		return
	}
	// One that hangs does not read, and must not make the recording wait.
	s.conn.SetWriteDeadline(now.Add(100 * time.Millisecond))
	if _, err := io.WriteString(s.conn, line+"\n"); err != nil {
		s.conn.Close()
		return
	}
	s.said, s.sent = line, now
}

// isSeen returns whether the bar shows the recording.
func (s *sign) isSeen() bool {
	s.lock.Lock()
	defer s.lock.Unlock()
	return s.conn != nil && time.Since(s.seen) < answersIn
}

func (s *sign) listen(conn net.Conn) {
	in := bufio.NewScanner(conn)
	for in.Scan() {
		s.lock.Lock()
		switch in.Text() {
		case "seen":
			s.seen = time.Now()
		case "stop":
			select {
			case s.pressed <- struct{}{}:
			default:
			}
		}
		s.lock.Unlock()
	}
	conn.Close()
	s.lock.Lock()
	defer s.lock.Unlock()
	if s.conn == conn {
		s.conn, s.seen = nil, time.Time{}
	}
}

// close takes the sign away.
func (s *sign) close() {
	s.lock.Lock()
	defer s.lock.Unlock()
	if s.conn != nil {
		s.conn.Close()
	}
}
