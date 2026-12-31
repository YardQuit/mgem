// SPDX-License-Identifier: GPL-3.0-or-later

package wayland

import (
	"encoding/binary"
	"errors"
	"image"
	"net"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"syscall"
	"testing"
	"time"
)

// compositor is one that has two screens, ONE and TWO, and gives pictures of 4 x 2 pixels, in which each
// pixel is 0x01020300 and its place.
type compositor struct {
	// Held while something is answered, and by the tests for what is below.
	sync.Mutex
	t    *testing.T
	conn *net.UnixConn
	// The objects that the client has made, by what they are.
	kinds map[uint32]string
	names map[uint32]string
	// memory is what the client has given for the pixels.
	memory *os.File
	in     []byte
	// format, width and stride are those of the next picture, and withheld is whether it has to wait for a
	// change.
	format, width, stride uint32
	withheld              bool
	// plain and changed count the pictures that were asked for at once, and after a change.
	plain, changed int
	waiting        uint32
}

func event(object uint32, event uint16, arguments ...any) []byte {
	w := []byte{0, 0, 0, 0, 0, 0, 0, 0}
	for _, one := range arguments {
		switch value := one.(type) {
		case int:
			w = binary.NativeEndian.AppendUint32(w, uint32(value))
		case uint32:
			w = binary.NativeEndian.AppendUint32(w, value)
		case string:
			w = binary.NativeEndian.AppendUint32(w, uint32(len(value)+1))
			w = append(w, value...)
			w = append(w, make([]byte, 4-len(value)%4)...)
		}
	}
	binary.NativeEndian.PutUint32(w, object)
	binary.NativeEndian.PutUint32(w[4:], uint32(len(w))<<16|uint32(event))
	return w
}

// send sends events in pieces, as a socket may.
func (c *compositor) send(events ...[]byte) {
	var all []byte
	for _, one := range events {
		all = append(all, one...)
	}
	for len(all) > 0 {
		n := min(len(all), 7)
		c.conn.Write(all[:n])
		all = all[n:]
	}
}

func (c *compositor) picture(frame uint32) {
	data := make([]byte, c.stride*2)
	for at := range uint32(2 * c.stride / 4) {
		binary.LittleEndian.PutUint32(data[4*at:], 0x01020300+at)
	}
	c.memory.WriteAt(data, 0)
	c.send(event(frame, frameReady, 0, 0, 0))
}

func (c *compositor) serve() {
	rights, piece := make([]byte, 64), make([]byte, 4096)
	for {
		n, more, _, _, err := c.conn.ReadMsgUnix(piece, rights)
		if err != nil || n == 0 {
			return
		}
		if messages, _ := syscall.ParseSocketControlMessage(rights[:more]); len(messages) > 0 {
			files, _ := syscall.ParseUnixRights(&messages[0])
			c.Lock()
			c.memory = os.NewFile(uintptr(files[0]), "memory")
			c.Unlock()
		}
		c.in = append(c.in, piece[:n]...)
		for len(c.in) >= 8 {
			head := binary.NativeEndian.Uint32(c.in[4:])
			m := message{binary.NativeEndian.Uint32(c.in), uint16(head), c.in[8 : head>>16]}
			c.in = c.in[head>>16:]
			c.Lock()
			c.take(m)
			c.Unlock()
		}
	}
}

func (c *compositor) take(m message) {
	in := m.arguments()
	switch kind := c.kinds[m.object]; {
	case m.object == display && m.event == displayRegistry:
		registry := in.number()
		c.kinds[registry] = "registry"
		c.send(event(registry, registryGlobal, 1, "wl_shm", 1), event(registry, registryGlobal, 2, "wl_seat", 9),
			event(registry, registryGlobal, 3, "wl_output", 4), event(registry, registryGlobal, 4, "wl_output", 4),
			event(registry, registryGlobal, 5, "zwlr_screencopy_manager_v1", 3))
	case m.object == display && m.event == displaySync:
		c.send(event(in.number(), callbackDone, 0))
	case kind == "registry":
		global, name, _ := in.number(), in.text(), in.number()
		object := in.number()
		c.kinds[object] = name
		if name == "wl_output" {
			c.names[object] = map[uint32]string{3: "ONE", 4: "TWO"}[global]
			c.send(event(object, 0, 0, 0, 0, 0, 0, "maker", "model", 0), event(object, outputName, c.names[object]))
		}
	case kind == "zwlr_screencopy_manager_v1":
		frame, _, output := in.number(), in.number(), in.number()
		c.kinds[frame] = "frame"
		if c.names[output] != "TWO" {
			c.t.Errorf("a picture of %q", c.names[output])
		}
		c.send(event(frame, frameBuffer, c.format, c.width, 2, c.stride), event(frame, frameBufferDone))
	case kind == "frame" && m.event == frameCopy:
		c.plain++
		c.picture(m.object)
	case kind == "frame" && m.event == frameCopyIfChange:
		c.changed++
		if c.waiting = m.object; !c.withheld {
			c.picture(m.object)
		}
	}
}

// open returns a made-up compositor and the screen TWO of it.
func open(t *testing.T) (*compositor, *Screen) {
	t.Setenv("XDG_RUNTIME_DIR", t.TempDir())
	t.Setenv("WAYLAND_DISPLAY", "wayland-test")
	path := filepath.Join(os.Getenv("XDG_RUNTIME_DIR"), "wayland-test")
	listener, err := net.ListenUnix("unix", &net.UnixAddr{Name: path, Net: "unix"})
	if err != nil {
		t.Fatal(err)
	}
	c := &compositor{t: t, kinds: map[uint32]string{}, names: map[uint32]string{}, format: 1, width: 4, stride: 16}
	ready := make(chan bool)
	go func() {
		c.conn, _ = listener.AcceptUnix()
		close(ready)
		c.serve()
	}()
	s, err := Open("TWO", true)
	if err != nil {
		t.Fatal(err)
	}
	<-ready
	t.Cleanup(func() { s.Close(); listener.Close() })
	return c, s
}

// with does something while the compositor does nothing.
func (c *compositor) with(do func()) {
	c.Lock()
	defer c.Unlock()
	do()
}

func soon() time.Time { return time.Now().Add(2 * time.Second) }

func TestPictures(t *testing.T) {
	c, s := open(t)
	for range 3 {
		if came, err := s.Next(soon()); !came || err != nil {
			t.Fatal(came, err)
		}
	}
	c.with(func() {
		if c.plain != 1 || c.changed != 2 {
			t.Error("only the first may come without a change:", c.plain, c.changed)
		}
	})
	if s.Size() != image.Pt(4, 2) {
		t.Error(s.Size())
	}
	out := make([]uint32, 9)
	s.Read(image.Rect(1, 0, 3, 2), out, 4)
	if out[0] != 0x020301 || out[1] != 0x020302 || out[2] != 0 || out[4] != 0x020305 || out[5] != 0x020306 {
		t.Errorf("%06x", out)
	}
	// The file for the pixels has no name.
	if left, _ := os.ReadDir(os.Getenv("XDG_RUNTIME_DIR")); len(left) != 1 {
		t.Error("left behind:", left)
	}
}

func TestNoChange(t *testing.T) {
	c, s := open(t)
	s.Next(soon())
	c.with(func() { c.withheld = true })
	for range 3 {
		if came, err := s.Next(time.Now().Add(50 * time.Millisecond)); came || err != nil {
			t.Error(came, err)
		}
	}
	c.with(func() {
		if c.changed != 1 {
			t.Error("it is asked for again:", c.changed)
		}
	})
	c.with(func() { c.picture(c.waiting) })
	if came, err := s.Next(soon()); !came || err != nil {
		t.Error("nothing comes after a change:", came, err)
	}
	s.Next(time.Now().Add(50 * time.Millisecond))
	// The one that waits is of no use then, also when it comes at last.
	if err := s.Again(); err != nil {
		t.Error(err)
	}
	c.with(func() { c.picture(c.waiting) })
	if came, err := s.Next(soon()); !came || err != nil {
		t.Error("a new one does not come at once:", came, err)
	}
}

func TestOtherSize(t *testing.T) {
	c, s := open(t)
	s.Next(soon())
	c.with(func() { c.width, c.stride = 8, 32 })
	if _, err := s.Next(soon()); !errors.Is(err, ErrChanged) {
		t.Error(err)
	}
}

func TestGone(t *testing.T) {
	c, s := open(t)
	s.Next(soon())
	c.with(func() { c.withheld = true })
	registry := s.registry
	c.send(event(registry, registryGone, 3))
	if came, err := s.Next(time.Now().Add(50 * time.Millisecond)); came || err != nil {
		t.Error("another screen has gone:", came, err)
	}
	c.send(event(registry, registryGone, 4))
	for range 2 {
		if _, err := s.Next(soon()); !errors.Is(err, ErrGone) {
			t.Error(err)
		}
	}
}

func TestRefused(t *testing.T) {
	c, s := open(t)
	c.send(event(display, 0, 5, 1, "no such thing"))
	if _, err := s.Next(soon()); err == nil || !strings.Contains(err.Error(), "no such thing") {
		t.Error(err)
	}
	if _, err := Open("THREE", false); err == nil {
		t.Error("a screen that there is not")
	}
	t.Setenv("WAYLAND_DISPLAY", "nowhere")
	if _, err := Open("TWO", false); err == nil {
		t.Error("no compositor")
	}
}

// A compositor that writes where there is no room is ended by the kernel.
func TestRoomIsTaken(t *testing.T) {
	t.Setenv("XDG_RUNTIME_DIR", t.TempDir())
	const size = 5 << 20
	file, err := inMemory(size)
	if err != nil {
		t.Fatal(err)
	}
	defer file.Close()
	facts, err := file.Stat()
	if err != nil {
		t.Fatal(err)
	}
	if taken := facts.Sys().(*syscall.Stat_t).Blocks * 512; facts.Size() != size || taken < size {
		t.Errorf("%d bytes long, with room for %d", facts.Size(), taken)
	}
	// Not more than there is: some disks look for that for minutes.
	if _, err := inMemory(-1); err == nil {
		t.Error("no room, no error")
	}
}

func TestBadShapes(t *testing.T) {
	for _, one := range []shape{{99, 4, 2, 16}, {1, 0, 2, 16}, {1, 4, 0, 16}, {1, 4, 2, 15}, {1, 1 << 30, 2, 1 << 31},
		// Its size does not fit into the number that Wayland has for it.
		{1, most, most, 4 * most}} {
		if err := (&Screen{}).fit(one); err == nil {
			t.Error("taken:", one)
		}
	}
}

func TestOrder(t *testing.T) {
	for format, value := range map[uint32]uint32{
		1: 0x00112233, 0x34324258: 0x00332211, 0x30335258: 0x11<<22 | 0x22<<12 | 0x33<<2, 0x30334258: 0x33<<22 | 0x22<<12 | 0x11<<2,
	} {
		s := &Screen{shape: shape{format, 1, 1, 4}, pixels: binary.LittleEndian.AppendUint32(nil, value|3<<30)}
		out := make([]uint32, 1)
		s.Read(image.Rect(0, 0, 1, 1), out, 1)
		if out[0] != 0x112233 {
			t.Errorf("%#x: %06x", format, out[0])
		}
	}
}
