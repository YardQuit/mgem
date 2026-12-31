// SPDX-License-Identifier: GPL-3.0-or-later

// Package film writes a moving GIF while its pictures come in, one after another. Of all pictures it
// keeps only the newest in memory.
package film

import (
	"bufio"
	"bytes"
	"encoding/binary"
	"image"
	"image/gif"
	"io"
	"time"
)

// Film is a GIF that is being written. It goes on for ever when it is shown.
type Film struct {
	out  io.Writer
	size image.Point
	// shown is the newest picture, and nil before the first.
	shown []uint32
	// next is that picture as it is to be written once it is known how long it was there, and since
	// when it is, in hundredths of a second.
	next    []byte
	since   int64
	written int64
	paint   painter
}

// New begins a film of pictures of this size.
func New(out io.Writer, size image.Point) *Film {
	return &Film{out: out, size: size}
}

// lengthPlace is where the time that a picture stays is in what gif writes for one.
const lengthPlace = 4

// Add shows a picture from this time of the film on. Its pixels are 0xRRGGBB, row by row, and are not
// kept. One that is like the one before only makes that one stay longer.
func (f *Film) Add(pixels []uint32, at time.Duration) error {
	first := f.shown == nil
	changed := image.Rectangle{Max: f.size}
	if first {
		if err := f.head(); err != nil {
			return err
		}
		f.shown = make([]uint32, len(pixels))
		f.paint.index = make([]uint8, len(pixels))
	} else if changed = difference(f.shown, pixels, f.size); changed.Empty() {
		return nil
	}
	if err := f.flush(at); err != nil {
		return err
	}
	picture := f.paint.picture(f.shown, pixels, f.size.X, changed, first)
	copy(f.shown, pixels)
	var out bytes.Buffer
	err := gif.EncodeAll(&out, &gif.GIF{
		Image:    []*image.Paletted{picture},
		Delay:    []int{0},
		Disposal: []byte{gif.DisposalNone},
		Config:   image.Config{Width: f.size.X, Height: f.size.Y},
	})
	if err != nil {
		return err
	}
	// A whole GIF of one picture. The film has a head and an end of its own.
	f.next = out.Bytes()[headLength : out.Len()-1]
	return nil
}

// Size returns how many bytes the film has so far.
func (f *Film) Size() int64 { return f.written + int64(len(f.next)) }

// Close ends the film at this time. A film without a picture has nothing in it.
func (f *Film) Close(at time.Duration) error {
	if f.shown == nil {
		return nil
	}
	if err := f.flush(at); err != nil {
		return err
	}
	return f.write([]byte{end})
}

const (
	// headLength is how long the head of a GIF is when it has no colours for all its pictures.
	headLength = 13
	end        = 0x3b
)

// Begins is what every film begins with.
const Begins = "GIF89a"

// head writes what is before the first picture.
func (f *Film) head() error {
	out := []byte(Begins)
	out = binary.LittleEndian.AppendUint16(out, uint16(f.size.X))
	out = binary.LittleEndian.AppendUint16(out, uint16(f.size.Y))
	out = append(out, 0, 0, 0)
	// That it begins again when it is over, for ever.
	out = append(out, 0x21, 0xff, 11)
	out = append(out, "NETSCAPE2.0\x03\x01\x00\x00\x00"...)
	return f.write(out)
}

// flush writes the picture that was shown until this time.
func (f *Film) flush(at time.Duration) error {
	now := int64(at / (10 * time.Millisecond))
	if f.next != nil {
		// Programs that show a GIF take less than two hundredths for a mistake and wait for ten.
		stays := min(max(now-f.since, 2), 0xffff)
		binary.LittleEndian.PutUint16(f.next[lengthPlace:], uint16(stays))
		now = f.since + stays
		if err := f.write(f.next); err != nil {
			return err
		}
		f.next = nil
	}
	f.since = now
	return nil
}

func (f *Film) write(data []byte) error {
	n, err := f.out.Write(data)
	f.written += int64(n)
	return err
}

// difference returns the smallest part that has all pixels in which two pictures differ.
func difference(one, other []uint32, size image.Point) image.Rectangle {
	found := image.Rectangle{Min: size}
	for y := range size.Y {
		a, b := one[y*size.X:(y+1)*size.X], other[y*size.X:(y+1)*size.X]
		left := 0
		for left < len(a) && a[left] == b[left] {
			left++
		}
		if left == len(a) {
			continue
		}
		right := len(a)
		for a[right-1] == b[right-1] {
			right--
		}
		found.Min.X, found.Max.X = min(found.Min.X, left), max(found.Max.X, right)
		found.Min.Y, found.Max.Y = min(found.Min.Y, y), y+1
	}
	return found
}

// Length returns how long a GIF lasts, by the time that each of its pictures stays. Of one that is broken it counts what
// can be read.
func Length(in io.Reader) time.Duration {
	from, stays := bufio.NewReader(in), int64(0)
	skip := func(count int) bool { n, _ := from.Discard(count); return n == count }
	// colours skips a list of colours, if the flags say that there is one.
	colours := func(flags byte) bool { return flags&0x80 == 0 || skip(3<<(flags&7+1)) }
	// blocks skips what is in blocks, up to an empty one.
	blocks := func() bool {
		for {
			if count, err := from.ReadByte(); err != nil || !skip(int(count)) {
				return false
			} else if count == 0 {
				return true
			}
		}
	}
	head := make([]byte, headLength)
	_, err := io.ReadFull(from, head)
	fine := err == nil && colours(head[10])
	for fine {
		kind, _ := from.ReadByte()
		switch kind {
		case 0x21:
			about, _ := from.Peek(6)
			if len(about) == 6 && about[0] == 0xf9 && about[1] == 4 {
				stays += int64(binary.LittleEndian.Uint16(about[3:]))
			}
			fine = skip(1) && blocks()
		case 0x2c:
			place := make([]byte, 9)
			_, err := io.ReadFull(from, place)
			fine = err == nil && colours(place[8]) && skip(1) && blocks()
		default:
			fine = false
		}
	}
	return time.Duration(stays) * 10 * time.Millisecond
}
