// SPDX-License-Identifier: GPL-3.0-or-later

package face

import (
	"bytes"
	"encoding/base64"
	"encoding/binary"
	"errors"
	"hash/crc32"
	"image"
	"image/color"
	"image/png"
	"math/rand"
	"os"
	"path/filepath"
	"strings"
	"syscall"
	"testing"
	"time"
)

func picture(wide, high int) []byte {
	points := image.NewNRGBA(image.Rect(0, 0, wide, high))
	points.Set(1, 2, color.NRGBA{200, 100, 50, 255})
	var made bytes.Buffer
	png.Encode(&made, points)
	return made.Bytes()
}

// part returns a part of a PNG.
func part(name, inside string) []byte {
	made := binary.BigEndian.AppendUint32(nil, uint32(len(inside)))
	made = append(made, name+inside...)
	return binary.BigEndian.AppendUint32(made, crc32.ChecksumIEEE(made[4:]))
}

// with puts parts after the header.
func with(data []byte, parts ...[]byte) []byte {
	return bytes.Join([][]byte{data[:33], bytes.Join(parts, nil), data[33:]}, nil)
}

func put(t *testing.T, data []byte) string {
	t.Helper()
	folder := t.TempDir()
	if err := os.WriteFile(filepath.Join(folder, "anna"), data, 0o644); err != nil {
		t.Fatal(err)
	}
	return folder
}

func me() uint32 { return uint32(os.Getuid()) }

func TestRead(t *testing.T) {
	const comment = "a place on the earth"
	for name, data := range map[string][]byte{
		"":    picture(side, side),
		"fox": with(picture(side, side), part("tEXt", "Comment\x00"+comment), part("tEXt", "MGEM drawing\x00fox")),
	} {
		got, err := read(put(t, data), me(), "anna")
		if err != nil || got.Drawing != name {
			t.Fatalf("%q, not %q: %v", got.Drawing, name, err)
		}
		made, err := base64.StdEncoding.DecodeString(strings.TrimPrefix(got.Picture, "data:image/png;base64,"))
		if err != nil {
			t.Fatal(err)
		}
		points, err := png.Decode(bytes.NewReader(made))
		if err != nil || points.Bounds() != image.Rect(0, 0, side, side) || points.At(1, 2) != (color.NRGBA{200, 100, 50, 255}) {
			t.Errorf("another picture: %v", err)
		}
		// It is made anew, with nothing else that was in the file.
		if bytes.Contains(made, []byte(comment)) || bytes.Contains(made, []byte("tEXt")) {
			t.Error("text of the file is in it")
		}
	}
}

// Only a text that is the mark and nothing else names a drawing.
func TestOtherMarks(t *testing.T) {
	for _, text := range []string{"My MGEM drawing\x00fox", "MGEM drawing\x00fox\n", "MGEM drawing\x00../fox", "MGEM drawing\x00"} {
		if got, err := read(put(t, with(picture(side, side), part("tEXt", text))), me(), "anna"); err != nil || got.Drawing != "" {
			t.Errorf("%q names %q: %v", text, got.Drawing, err)
		}
	}
}

// Of a picture without packing nothing is refused for its size.
func TestLargest(t *testing.T) {
	points := image.NewNRGBA(image.Rect(0, 0, side, side))
	rand.New(rand.NewSource(1)).Read(points.Pix)
	var made bytes.Buffer
	(&png.Encoder{CompressionLevel: png.NoCompression}).Encode(&made, points)
	if _, err := read(put(t, made.Bytes()), me(), "anna"); err != nil {
		t.Error(err)
	}
}

func TestRefused(t *testing.T) {
	good := picture(side, side)
	huge := bytes.Clone(good)
	binary.BigEndian.PutUint32(huge[16:], 1<<30)
	binary.BigEndian.PutUint32(huge[29:], crc32.ChecksumIEEE(huge[12:29]))
	for name, data := range map[string][]byte{
		"empty": {}, "text": []byte("no picture"), "cut off": good[:len(good)/2], "only a header": good[:33], "a header cut off": good[:20],
		"smaller": picture(side-1, side), "higher": picture(side, side+1), "said to be huge": huge,
		"too large a file": with(good, part("tEXt", strings.Repeat("a", most))),
		"SVG":              []byte(`<svg xmlns="http://www.w3.org/2000/svg" width="192" height="192"/>`),
	} {
		if got, err := read(put(t, data), me(), "anna"); err == nil || got != (Face{}) {
			t.Errorf("%s is taken", name)
		}
	}
}

func TestStrangeFiles(t *testing.T) {
	folder := put(t, picture(side, side))
	refused := func(what string, owner uint32, login string) {
		t.Helper()
		began := time.Now()
		if _, err := read(folder, owner, login); err == nil {
			t.Errorf("%s is taken", what)
		} else if errors.Is(err, os.ErrNotExist) {
			t.Errorf("%s is not there at all", what)
		}
		if time.Since(began) > time.Second {
			t.Errorf("%s is waited for", what)
		}
	}
	refused("one of somebody else", me()+1, "anna")
	os.Symlink("anna", filepath.Join(folder, "link"))
	refused("a link", me(), "link")
	os.Symlink("/dev/zero", filepath.Join(folder, "zero"))
	refused("a link to a device", me(), "zero")
	syscall.Mkfifo(filepath.Join(folder, "pipe"), 0o644)
	refused("a pipe", me(), "pipe")
	os.Mkdir(filepath.Join(folder, "folder"), 0o755)
	refused("a folder", me(), "folder")
	refused("a path", me(), "../"+filepath.Base(folder)+"/anna")
	refused("no name", me(), "")
	if _, err := read(folder, me(), "erik"); !errors.Is(err, os.ErrNotExist) {
		t.Errorf("without a picture: %v", err)
	}
}

func FuzzDrawing(f *testing.F) {
	f.Add(with(picture(side, side), part("tEXt", "MGEM drawing\x00fox")))
	f.Add([]byte("\x89PNG\r\n\x1a\n\xff\xff\xff\xfftEXt        "))
	f.Fuzz(func(t *testing.T, data []byte) {
		if len(data) < 8 {
			return
		}
		if name := drawing(data); strings.Trim(name, "abcdefghijklmnopqrstuvwxyz") != "" {
			t.Errorf("%q", name)
		}
	})
}
