// SPDX-License-Identifier: GPL-3.0-or-later

package film

import (
	"bytes"
	"errors"
	"image"
	"image/color"
	"image/draw"
	"image/gif"
	"math/rand/v2"
	"testing"
	"time"
)

const paper, ink, desk = 0xfaf8f2, 0x101010, 0x4fc46a

// screen is a picture with flat areas and a photograph in the middle, whose colours are moved by some pixels.
func screen(size image.Point, moved int) []uint32 {
	pixels := make([]uint32, size.X*size.Y)
	random := rand.New(rand.NewPCG(1, 2))
	for at := range pixels {
		x, y := at%size.X, at/size.X
		switch {
		case y < size.Y/10:
			pixels[at] = paper
		case y == size.Y/10:
			pixels[at] = ink
		case image.Pt(x, y).In(photograph(size)):
			red, green := uint32((x+moved)*255/size.X)&255, uint32(y*255/size.Y)
			pixels[at] = red<<16 | green<<8 | uint32(120+random.IntN(8))
		default:
			pixels[at] = desk
		}
	}
	return pixels
}

func photograph(size image.Point) image.Rectangle {
	return image.Rect(size.X/4, size.Y/4, size.X*3/4, size.Y*3/4)
}

// shown returns the pictures of a film as one sees them, one after another, and how long each stays.
func shown(t *testing.T, film []byte) ([][]uint32, []int) {
	t.Helper()
	all, err := gif.DecodeAll(bytes.NewReader(film))
	if err != nil {
		t.Fatal(err)
	}
	screen := image.NewRGBA(image.Rect(0, 0, all.Config.Width, all.Config.Height))
	var found [][]uint32
	for _, one := range all.Image {
		draw.Draw(screen, one.Rect, one, one.Rect.Min, draw.Over)
		pixels := make([]uint32, 0, len(screen.Pix)/4)
		for at := 0; at < len(screen.Pix); at += 4 {
			if screen.Pix[at+3] != 255 {
				t.Fatal("one can see through it")
			}
			pixels = append(pixels, uint32(screen.Pix[at])<<16|uint32(screen.Pix[at+1])<<8|uint32(screen.Pix[at+2]))
		}
		found = append(found, pixels)
	}
	return found, all.Delay
}

// written returns the film of these pictures, a tenth of a second each.
func written(t *testing.T, size image.Point, pictures ...[]uint32) []byte {
	t.Helper()
	var out bytes.Buffer
	f := New(&out, size)
	for at, one := range pictures {
		if err := f.Add(one, time.Duration(at)*100*time.Millisecond); err != nil {
			t.Fatal(err)
		}
	}
	if err := f.Close(time.Duration(len(pictures)) * 100 * time.Millisecond); err != nil {
		t.Fatal(err)
	}
	if f.Size() != int64(out.Len()) {
		t.Errorf("it says %d bytes and has %d", f.Size(), out.Len())
	}
	return out.Bytes()
}

func TestFewColoursAreExact(t *testing.T) {
	size := image.Pt(64, 40)
	random := rand.New(rand.NewPCG(3, 4))
	var pictures [][]uint32
	for range 20 {
		var few [255]uint32
		for at := range few {
			few[at] = random.Uint32N(1 << 24)
		}
		one := make([]uint32, size.X*size.Y)
		if len(pictures) > 0 {
			copy(one, pictures[len(pictures)-1])
		}
		// A part of its own changes in each.
		part := image.Rect(random.IntN(30), random.IntN(20), 31+random.IntN(33), 21+random.IntN(19))
		for y := part.Min.Y; y < part.Max.Y; y++ {
			for x := part.Min.X; x < part.Max.X; x++ {
				if random.IntN(3) > 0 {
					one[y*size.X+x] = few[random.IntN(255)]
				}
			}
		}
		pictures = append(pictures, one)
	}
	found, _ := shown(t, written(t, size, pictures...))
	for at := range pictures {
		for place, want := range pictures[at] {
			if found[at][place] != want {
				t.Fatalf("picture %d has %06x at %d and not %06x", at, found[at][place], place, want)
			}
		}
	}
}

func TestManyColours(t *testing.T) {
	size := image.Pt(320, 200)
	pictures := [][]uint32{screen(size, 0), screen(size, 30), screen(size, 60)}
	found, _ := shown(t, written(t, size, pictures...))
	for at, one := range pictures {
		most, sum := 0, 0
		for place, want := range one {
			got := found[at][place]
			if !image.Pt(place%size.X, place/size.X).In(photograph(size)) {
				if got != want {
					t.Fatalf("the flat colour %06x became %06x", want, got)
				}
				continue
			}
			for _, shift := range []uint{16, 8, 0} {
				off := int(want>>shift&255) - int(got>>shift&255)
				most, sum = max(most, off, -off), sum+max(off, -off)
			}
		}
		area := photograph(size)
		if mean := float64(sum) / float64(area.Dx()*area.Dy()*3); mean > 6 || most > 40 {
			t.Errorf("a photograph is off by %.1f and at most %d", mean, most)
		}
	}
}

func TestAlike(t *testing.T) {
	size := image.Pt(30, 20)
	one, other := screen(size, 0), screen(size, 0)
	other[31]++
	var out bytes.Buffer
	f := New(&out, size)
	for at := range 50 {
		f.Add(one, time.Duration(at)*100*time.Millisecond)
	}
	before := f.Size()
	f.Add(other, 5*time.Second)
	if more := f.Size() - before; more > 60 {
		t.Errorf("one other pixel takes %d bytes", more)
	}
	f.Add(one, 5*time.Second+4*time.Millisecond)
	f.Close(7 * time.Second)
	found, stays := shown(t, out.Bytes())
	// The second would be too short for what shows it, and the third is that much shorter.
	if len(found) != 3 || stays[0] != 500 || stays[1] != 2 || stays[2] != 198 {
		t.Error(len(found), stays)
	}
	if found[1][31] != other[31] || found[2][31] != one[31] {
		t.Error("the pixel is another one")
	}
}

func TestTimes(t *testing.T) {
	size := image.Pt(2, 2)
	var out bytes.Buffer
	f := New(&out, size)
	at := time.Duration(0)
	for n := range 600 {
		f.Add([]uint32{uint32(n), 0, 0, 0}, at)
		at += 103_700 * time.Microsecond
	}
	f.Close(at)
	_, stays := shown(t, out.Bytes())
	sum := 0
	for _, one := range stays {
		sum += one
	}
	if len(stays) != 600 || sum != int(at/(10*time.Millisecond)) {
		t.Errorf("%d pictures take %d hundredths and not %v", len(stays), sum, at)
	}
}

func TestLength(t *testing.T) {
	size := image.Pt(300, 200)
	film := written(t, size, screen(size, 0), screen(size, 9), screen(size, 90), screen(size, 5))
	if got := Length(bytes.NewReader(film)); got != 400*time.Millisecond {
		t.Error(got)
	}
	// Broken off anywhere it ends, with no more than all of it has.
	for at := 0; at < len(film); at += 1 + len(film)/500 {
		if got := Length(bytes.NewReader(film[:at])); got < 0 || got > 400*time.Millisecond {
			t.Error(at, got)
		}
	}
	// One of another program, with a list of colours for all its pictures.
	var other bytes.Buffer
	picture := image.NewPaletted(image.Rect(0, 0, 5, 5), color.Palette{color.Black, color.White, color.White})
	gif.EncodeAll(&other, &gif.GIF{Image: []*image.Paletted{picture, picture}, Delay: []int{150, 700},
		Config: image.Config{ColorModel: picture.Palette, Width: 5, Height: 5}})
	if got := Length(&other); got != 8500*time.Millisecond {
		t.Error(got)
	}
}

func TestEdges(t *testing.T) {
	var out bytes.Buffer
	if f := New(&out, image.Pt(5, 5)); f.Close(time.Second) != nil || out.Len() != 0 {
		t.Error("a film without a picture")
	}
	found, _ := shown(t, written(t, image.Pt(1, 1), []uint32{0xffffff}, []uint32{0}))
	if len(found) != 2 || found[0][0] != 0xffffff || found[1][0] != 0 {
		t.Error(found)
	}
	// One that has a colour more than there is room for, all of them different.
	for _, number := range []int{254, 255, 256, 257} {
		one, other := make([]uint32, number), make([]uint32, number)
		for at := range other {
			other[at] = uint32(at+1) << 4
		}
		shown(t, written(t, image.Pt(number, 1), one, other))
	}
}

type full struct{ room int }

var errFull = errors.New("full")

func (f *full) Write(data []byte) (int, error) {
	if f.room -= len(data); f.room < 0 {
		return 0, errFull
	}
	return len(data), nil
}

func TestFull(t *testing.T) {
	size := image.Pt(100, 100)
	f := New(&full{4000}, size)
	var err error
	for at := 0; at < 100 && err == nil; at++ {
		err = f.Add(screen(size, at), time.Duration(at)*time.Second)
	}
	if !errors.Is(err, errFull) {
		t.Error(err)
	}
}

func BenchmarkWholeScreen(b *testing.B) {
	for _, size := range []image.Point{{800, 600}, {1920, 1080}, {2880, 1920}} {
		b.Run(size.String(), func(b *testing.B) {
			// All pixels change.
			one, other := screen(size, 0), screen(size, 40)
			for at := range other {
				other[at] ^= 0x010101
			}
			var out bytes.Buffer
			f := New(&out, size)
			for n := 0; b.Loop(); n++ {
				out.Reset()
				f.Add([][]uint32{one, other}[n%2], time.Duration(n)*100*time.Millisecond)
			}
			b.ReportMetric(float64(f.Size())/float64(b.N)/1000, "kB/picture")
		})
	}
}
