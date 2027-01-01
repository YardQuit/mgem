// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"bufio"
	"encoding/json"
	"net"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"sync"
	"time"
)

// entry is one thing that is shared, as the menu bar shows it.
type entry struct {
	// Number is what the bar ends it by.
	Number int `json:"number"`
	// Who is the program, What is what it gets, and Since when it began, in seconds since 1970.
	Who   string `json:"who"`
	What  string `json:"what"`
	Since int64  `json:"since"`
}

// bar is what the menu bar shows of all that is shared. mgem-shell listens for it: a line with the whole list, in JSON,
// is sent whenever it changes, and once more when mgem-shell has been started again. It sends "stop", or "stop" and a
// number, when that is asked for there. When the connection ends, the bar shows nothing any longer.
type bar struct {
	path string
	// stop ends one thing, or all with 0.
	stop func(number int)

	lock sync.Mutex
	list []entry
	// changed has something in it when the list is to be sent, and runs is whether somebody does that.
	changed chan struct{}
	runs    bool
}

func newBar(stop func(number int)) *bar {
	return &bar{path: filepath.Join(os.Getenv("XDG_RUNTIME_DIR"), "mgem-sharing-"+os.Getenv("WAYLAND_DISPLAY")),
		stop: stop, changed: make(chan struct{}, 1)}
}

// show has the bar show this list, which can be empty.
func (b *bar) show(list []entry) {
	b.lock.Lock()
	defer b.lock.Unlock()
	b.list = list
	select {
	case b.changed <- struct{}{}:
	default:
	}
	if !b.runs && len(list) > 0 {
		b.runs = true
		go b.keep()
	}
}

// keep sends the list for as long as something is in it, to one mgem-shell after another.
func (b *bar) keep() {
	for {
		if conn, err := net.DialTimeout("unix", b.path, time.Second); err == nil {
			b.serve(conn)
		}
		b.lock.Lock()
		if len(b.list) == 0 {
			b.runs = false
			b.lock.Unlock()
			return
		}
		b.lock.Unlock()
		time.Sleep(time.Second)
	}
}

// serve sends the list over one connection, until that ends or the list is empty.
func (b *bar) serve(conn net.Conn) {
	ended := make(chan struct{})
	go func() {
		defer close(ended)
		for in := bufio.NewScanner(conn); in.Scan(); {
			word, number, _ := strings.Cut(in.Text(), " ")
			which, err := strconv.Atoi(number)
			if word == "stop" && (number == "" || err == nil && which > 0) {
				b.stop(which)
			}
		}
	}()
	defer func() {
		conn.Close()
		<-ended
	}()
	for {
		b.lock.Lock()
		list := b.list
		b.lock.Unlock()
		if len(list) == 0 {
			return
		}
		// One that hangs does not read.
		conn.SetWriteDeadline(time.Now().Add(time.Second))
		if err := json.NewEncoder(conn).Encode(list); err != nil {
			return
		}
		select {
		case <-b.changed:
		case <-ended:
			return
		}
	}
}
