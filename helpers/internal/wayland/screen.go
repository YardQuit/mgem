// SPDX-License-Identifier: GPL-3.0-or-later

package wayland

import (
	"encoding/binary"
	"errors"
	"fmt"
	"image"
	"io/fs"
	"math"
	"os"
	"syscall"
	"time"
)

// Requests of the objects that are used, by their place in the protocol.
const (
	displaySync       = 0
	displayRegistry   = 1
	registryBind      = 0
	shmPool           = 0
	poolBuffer        = 0
	poolDestroy       = 1
	bufferDestroy     = 0
	managerCapture    = 0
	frameCopy         = 0
	frameDestroy      = 1
	frameCopyIfChange = 2
)

// Their events.
const (
	registryGlobal  = 0
	registryGone    = 1
	callbackDone    = 0
	outputName      = 4
	frameBuffer     = 0
	frameReady      = 2
	frameFailed     = 3
	frameBufferDone = 6
)

// ErrGone says that there are no more pictures of the screen: it was unplugged or switched off.
var ErrGone = errors.New("the screen is gone")

// ErrChanged says that the screen has another size than when the pictures began.
var ErrChanged = errors.New("the screen has changed")

// Screen gives pictures of one screen, in its own pixels.
type Screen struct {
	wire *wire
	// pointer is whether the mouse pointer is in them.
	pointer bool
	// The objects of Wayland, and the name of the screen among all that the compositor has.
	registry, shm, manager, output, global uint32
	// frame is the picture that was asked for and has not come yet, or 0.
	frame uint32
	begun bool
	// What the picture is written to.
	buffer uint32
	shape  shape
	pixels []byte
	gone   bool
}

// shape is how the pixels of a picture lie in memory.
type shape struct{ format, width, height, stride uint32 }

// most is the largest side of a screen that is taken.
const most = 32768

// Open connects to the compositor for pictures of the screen with this name, such as "DP-1".
func Open(name string, pointer bool) (*Screen, error) {
	w, err := connect()
	if err != nil {
		return nil, err
	}
	s := &Screen{wire: w, pointer: pointer}
	if err := s.find(name); err != nil {
		w.conn.Close()
		return nil, err
	}
	return s, nil
}

// Close ends the connection.
func (s *Screen) Close() {
	s.wire.conn.Close()
	if s.pixels != nil {
		syscall.Munmap(s.pixels)
		s.pixels = nil
	}
}

// find takes hold of the screen and of what else is needed.
func (s *Screen) find(name string) error {
	s.wire.conn.SetReadDeadline(time.Now().Add(answers))
	s.registry = s.wire.object()
	if err := s.wire.send(display, displayRegistry, s.registry); err != nil {
		return err
	}
	outputs := map[uint32]uint32{}
	bind := func(global uint32, kind string, version uint32) (uint32, error) {
		object := s.wire.object()
		return object, s.wire.send(s.registry, registryBind, global, kind, version, object)
	}
	// The first answer says what there is, the second what the screens are called.
	for range 2 {
		err := s.sync(func(m message) error {
			in := m.arguments()
			switch {
			case m.object == s.registry && m.event == registryGlobal:
				global, kind, version := in.number(), in.text(), in.number()
				var err error
				switch {
				case kind == "wl_shm":
					s.shm, err = bind(global, kind, 1)
				case kind == "zwlr_screencopy_manager_v1" && version >= 3:
					s.manager, err = bind(global, kind, 3)
				case kind == "wl_output" && version >= 4:
					var output uint32
					output, err = bind(global, kind, 4)
					outputs[output] = global
				}
				return err
			case outputs[m.object] != 0 && m.event == outputName && in.text() == name:
				s.output, s.global = m.object, outputs[m.object]
			}
			return nil
		})
		if err != nil {
			return err
		}
	}
	if s.shm == 0 || s.manager == 0 {
		return errors.New("the compositor gives no pictures of the screen")
	}
	if s.output == 0 {
		return fmt.Errorf("there is no screen %q", name)
	}
	return nil
}

// sync waits until the compositor has done all that it was asked for, and gives each event to do.
func (s *Screen) sync(do func(message) error) error {
	done := s.wire.object()
	if err := s.wire.send(display, displaySync, done); err != nil {
		return err
	}
	for {
		m, err := s.wire.receive()
		if err != nil || m.object == done && m.event == callbackDone {
			return err
		}
		if err := do(m); err != nil {
			return err
		}
	}
}

// Next waits until something on the screen has changed since the last picture, but not longer than
// until a time, and returns whether there is a new picture. The first comes at once.
func (s *Screen) Next(until time.Time) (bool, error) {
	if s.gone {
		return false, ErrGone
	}
	s.wire.conn.SetReadDeadline(until)
	for {
		if err := s.ask(); err != nil {
			return false, err
		}
		m, err := s.wire.receive()
		if errors.Is(err, os.ErrDeadlineExceeded) {
			return false, nil
		}
		if err != nil {
			return false, err
		}
		in := m.arguments()
		switch {
		case m.object == s.registry && m.event == registryGone && in.number() == s.global:
			s.gone = true
			return false, ErrGone
		case m.object != s.frame:
		case m.event == frameBuffer:
			if err := s.fit(shape{in.number(), in.number(), in.number(), in.number()}); err != nil {
				return false, err
			}
		case m.event == frameBufferDone:
			request := uint16(frameCopyIfChange)
			if !s.begun {
				request = frameCopy
			}
			if err := s.wire.send(s.frame, request, s.buffer); err != nil {
				return false, err
			}
		case m.event == frameReady, m.event == frameFailed:
			err := s.wire.send(s.frame, frameDestroy)
			s.frame = 0
			if m.event == frameFailed {
				// The next one tells whether the screen is gone, or only was busy.
				return false, err
			}
			s.begun = true
			return true, err
		}
	}
}

// ask asks for a picture, unless one is on its way.
func (s *Screen) ask() error {
	if s.frame != 0 {
		return nil
	}
	var pointer uint32
	if s.pointer {
		pointer = 1
	}
	s.frame = s.wire.object()
	return s.wire.send(s.manager, managerCapture, s.frame, pointer, s.output)
}

// fit makes the memory for a picture of this shape, the first time.
func (s *Screen) fit(wanted shape) error {
	if s.pixels != nil {
		if wanted != s.shape {
			return ErrChanged
		}
		return nil
	}
	if order[wanted.format] == nil {
		return fmt.Errorf("the pixels of the screen are of an unknown kind, %#x", wanted.format)
	}
	if wanted.width < 1 || wanted.height < 1 || wanted.width > most || wanted.height > most ||
		wanted.stride < wanted.width*4 || wanted.stride > most*8 ||
		// Wayland tells the size of the memory in 32 bits.
		int64(wanted.stride)*int64(wanted.height) > math.MaxInt32 {
		return fmt.Errorf("%d x %d is no size for a screen", wanted.width, wanted.height)
	}
	size := int64(wanted.stride) * int64(wanted.height)
	file, err := inMemory(size)
	if err != nil {
		return err
	}
	defer file.Close()
	pixels, err := syscall.Mmap(int(file.Fd()), 0, int(size), syscall.PROT_READ, syscall.MAP_SHARED)
	if err != nil {
		return err
	}
	s.pixels, s.shape = pixels, wanted
	pool := s.wire.object()
	s.buffer = s.wire.object()
	return errors.Join(
		s.wire.send(s.shm, shmPool, pool, file, int32(size)),
		s.wire.send(pool, poolBuffer, s.buffer, int32(0), int32(wanted.width), int32(wanted.height),
			int32(wanted.stride), wanted.format),
		s.wire.send(pool, poolDestroy))
}

// inMemory returns a file of this size in memory that has no name. The room for it is taken at once: a compositor that
// writes into a file for which there is none is ended for it, with all that is open.
func inMemory(size int64) (*os.File, error) {
	folder := os.Getenv("XDG_RUNTIME_DIR")
	file, err := os.CreateTemp(folder, "mgem-screen-*")
	if err != nil {
		return nil, err
	}
	if err := errors.Join(os.Remove(file.Name()), takeRoom(file, size)); err != nil {
		file.Close()
		return nil, &fs.PathError{Op: "take room in", Path: folder, Err: err}
	}
	return file, nil
}

// takeRoom makes a new file so long, with room for all of it.
func takeRoom(file *os.File, size int64) error {
	for {
		// A signal cuts it off, and the runtime of Go sends itself some.
		if err := syscall.Fallocate(int(file.Fd()), 0, 0, size); !errors.Is(err, syscall.EINTR) {
			return err
		}
	}
}

// Size returns the width and the height of the pictures. Hyprland gives them as one sees them, also when
// the screen is turned.
func (s *Screen) Size() image.Point { return image.Pt(int(s.shape.width), int(s.shape.height)) }

// order has the place of red, green and blue in the pixels of each kind that is known.
var order = map[uint32]*[3]uint{
	0:          {16, 8, 0},  // ARGB8888
	1:          {16, 8, 0},  // XRGB8888
	0x34324241: {0, 8, 16},  // ABGR8888
	0x34324258: {0, 8, 16},  // XBGR8888
	0x30335241: {22, 12, 2}, // ARGB2101010, of which the lowest two bits are left out
	0x30335258: {22, 12, 2}, // XRGB2101010
	0x30334241: {2, 12, 22}, // ABGR2101010
	0x30334258: {2, 12, 22}, // XBGR2101010
}

// Again has the next picture come at once, as the first does, whether anything has changed or not.
func (s *Screen) Again() error {
	s.begun = false
	if s.frame == 0 {
		return nil
	}
	frame := s.frame
	s.frame = 0
	return s.wire.send(frame, frameDestroy)
}

// Read writes a part of the picture to out, a pixel in each number as 0xRRGGBB. Its rows begin stride
// numbers apart.
func (s *Screen) Read(part image.Rectangle, out []uint32, stride int) {
	place := order[s.shape.format]
	red, green, blue := place[0], place[1], place[2]
	plain := red == 16 && green == 8 && blue == 0
	for y := range part.Dy() {
		row := out[y*stride:][:part.Dx()]
		at := (part.Min.Y+y)*int(s.shape.stride) + part.Min.X*4
		from := s.pixels[at : at+4*len(row)]
		if plain {
			for x := range row {
				row[x] = binary.LittleEndian.Uint32(from[4*x:]) & 0xffffff
			}
			continue
		}
		for x := range row {
			value := binary.LittleEndian.Uint32(from[4*x:])
			row[x] = value>>red&0xff<<16 | value>>green&0xff<<8 | value>>blue&0xff
		}
	}
}
