// SPDX-License-Identifier: GPL-3.0-or-later

// Package wayland gets pictures of a screen from the compositor, one after another, by the protocol
// wlr-screencopy. It speaks only as much of Wayland as that takes.
package wayland

import (
	"encoding/binary"
	"errors"
	"fmt"
	"io"
	"net"
	"os"
	"path/filepath"
	"syscall"
	"time"
)

// display is the object that every connection begins with.
const display = 1

// answers is how long the compositor may take to hear something, and to say what it has.
const answers = 5 * time.Second

// longest is how long a message can be, as its length has 16 bits.
const longest = 1<<16 - 1

// message is one that the compositor has sent: which event it is of which object, and its arguments.
type message struct {
	object uint32
	event  uint16
	body   []byte
}

// wire is a connection to the compositor.
type wire struct {
	conn *net.UnixConn
	// last is the newest object that was made.
	last uint32
	// in is what has come and is not a whole message yet.
	in []byte
}

// connect opens a connection to the compositor of the session.
func connect() (*wire, error) {
	path := os.Getenv("WAYLAND_DISPLAY")
	if path == "" {
		return nil, errors.New("WAYLAND_DISPLAY is not set")
	}
	if !filepath.IsAbs(path) {
		path = filepath.Join(os.Getenv("XDG_RUNTIME_DIR"), path)
	}
	conn, err := net.DialUnix("unix", nil, &net.UnixAddr{Name: path, Net: "unix"})
	if err != nil {
		return nil, err
	}
	return &wire{conn: conn, last: display}, nil
}

// object returns the number for a new object.
func (w *wire) object() uint32 {
	w.last++
	return w.last
}

// send asks something of an object. An argument is a uint32, an int32, a string or an *os.File.
func (w *wire) send(object uint32, request uint16, arguments ...any) error {
	out := make([]byte, 8, 64)
	var rights []byte
	for _, argument := range arguments {
		switch value := argument.(type) {
		case uint32:
			out = binary.NativeEndian.AppendUint32(out, value)
		case int32:
			out = binary.NativeEndian.AppendUint32(out, uint32(value))
		case string:
			out = binary.NativeEndian.AppendUint32(out, uint32(len(value)+1))
			out = append(out, value...)
			out = append(out, make([]byte, 4-len(value)%4)...)
		case *os.File:
			rights = syscall.UnixRights(int(value.Fd()))
		default:
			panic(fmt.Sprintf("%T is no argument in Wayland", argument))
		}
	}
	binary.NativeEndian.PutUint32(out, object)
	binary.NativeEndian.PutUint32(out[4:], uint32(len(out))<<16|uint32(request))
	w.conn.SetWriteDeadline(time.Now().Add(answers))
	_, _, err := w.conn.WriteMsgUnix(out, rights, nil)
	return err
}

// receive returns the next message. After an error that is a timeout it can be called again, and
// nothing is lost.
func (w *wire) receive() (message, error) {
	for {
		if len(w.in) >= 8 {
			head := binary.NativeEndian.Uint32(w.in[4:])
			length := int(head >> 16)
			if length < 8 {
				return message{}, errors.New("a message of Wayland is broken")
			}
			if len(w.in) >= length {
				got := message{binary.NativeEndian.Uint32(w.in), uint16(head), w.in[8:length:length]}
				w.in = w.in[length:]
				if got.object == display && got.event == 0 {
					in := got.arguments()
					object, code, text := in.number(), in.number(), in.text()
					return message{}, fmt.Errorf("the compositor refuses object %d: %s (%d)", object, text, code)
				}
				return got, nil
			}
		}
		piece := make([]byte, longest)
		n, err := w.conn.Read(piece)
		if err != nil {
			return message{}, err
		}
		if n == 0 {
			return message{}, io.ErrUnexpectedEOF
		}
		w.in = append(w.in, piece[:n]...)
	}
}

// arguments reads the arguments of a message, one after another. What is missing is 0 or empty.
type arguments struct{ rest []byte }

func (m message) arguments() *arguments { return &arguments{m.body} }

func (a *arguments) number() uint32 {
	if len(a.rest) < 4 {
		a.rest = nil
		return 0
	}
	value := binary.NativeEndian.Uint32(a.rest)
	a.rest = a.rest[4:]
	return value
}

func (a *arguments) text() string {
	length := int(a.number())
	padded := (length + 3) &^ 3
	if length < 1 || padded > len(a.rest) {
		a.rest = nil
		return ""
	}
	text := string(a.rest[:length-1])
	a.rest = a.rest[padded:]
	return text
}
