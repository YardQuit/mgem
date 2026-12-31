// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"context"
	"crypto/sha256"
	"fmt"
	"image"
	"image/png"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"strings"
	"sync"
	"time"

	"mgem/helpers/internal/whole"
)

const (
	// maxSide is how many points a picture that is sent may have along a side.
	maxSide = 4096
	// side is the largest that one is shown, in points of the screen: 48 at twice the size.
	side = 96
	// How many pictures wait, and how many names of icons are remembered.
	maxWaiting, maxNames = 16, 200
	// maxWaitingOne is how many of these can be of one program, with the one that is being made.
	maxWaitingOne = 2
	// After so many new files, those that no notice has any more are looked for.
	tidyAfter = 100
	// Seconds that reading one file may take. icons.py ends by itself before that.
	patience = 8 * time.Second
)

// pictureName is the name of a PNG in the folder for these, as Pictures/icons.py writes them too.
var pictureName = regexp.MustCompile(`^[0-9a-f]{64}-\d{1,6}x\d{1,6}\.png$`)

// drawn is what came of the picture for a notice: the name of a file, and the name of the icon
// when it is from the icon theme. Both are empty for none.
type drawn struct {
	id, rev uint32
	picture string
	themed  bool
}

type job struct {
	id, rev uint32
	program string
	look    drawing
}

// pictures makes the PNGs that are shown, one after another and beside everything else. What a
// program sends as points is only made smaller here. A file is read by Pictures/icons.py, in the
// sandbox for pictures.
type pictures struct {
	folder string
	reader []string
	jobs   chan job
	done   chan drawn
	// names has the PNG for each name in the icon theme that was read. Only the worker uses it.
	names map[string]string

	lock sync.Mutex
	// of has how many each program has waiting.
	of map[string]int
}

func newPictures(folder, script string) *pictures {
	p := &pictures{
		folder: folder, reader: []string{"/usr/bin/python3", "-I", "-X", "utf8", script, folder, "files"},
		jobs: make(chan job, maxWaiting), done: make(chan drawn, maxWaiting), names: map[string]string{},
		of: map[string]int{},
	}
	go func() {
		for one := range p.jobs {
			picture, themed := p.make(one.look)
			p.count(one.program, -1)
			if picture != "" {
				p.done <- drawn{one.id, one.rev, picture, themed}
			}
		}
	}()
	return p
}

// count adds to what a program has waiting, and returns whether that is within its share.
func (p *pictures) count(program string, more int) bool {
	p.lock.Lock()
	defer p.lock.Unlock()
	p.of[program] += more
	fits := p.of[program] <= maxWaitingOne
	if p.of[program] == 0 {
		delete(p.of, program)
	}
	return fits
}

// drop deletes one of the PNGs.
func (p *pictures) drop(name string) {
	if pictureName.MatchString(name) {
		os.Remove(filepath.Join(p.folder, name))
	}
}

// want has the picture of a notice made. When too many wait, of all or of its program, it goes without.
func (p *pictures) want(n *notice, look drawing) {
	if look.points == nil && len(look.sources) == 0 {
		return
	}
	program := n.program()
	if p.count(program, 1) {
		select {
		case p.jobs <- job{n.ID, n.Rev, program, look}:
			return
		default:
		}
	}
	p.count(program, -1)
}

func (p *pictures) make(look drawing) (picture string, themed bool) {
	if look.points != nil {
		if name, err := p.write(look.points.smaller()); err == nil {
			return name, false
		}
	}
	for _, source := range look.sources {
		if source[0] == '/' {
			if name := p.read("", source); name != "" {
				return name, false
			}
			continue
		}
		name, known := p.names[source]
		if known {
			_, err := os.Stat(filepath.Join(p.folder, name))
			known = err == nil
		}
		if !known {
			name = p.read(source)
		}
		if name != "" {
			if len(p.names) >= maxNames {
				clear(p.names)
			}
			p.names[source] = name
			return name, true
		}
	}
	return "", false
}

// read has a file or an icon read and returns the name of the PNG, or an empty text.
func (p *pictures) read(source ...string) string {
	limit, cancel := context.WithTimeout(context.Background(), patience)
	defer cancel()
	command := exec.CommandContext(limit, p.reader[0], append(p.reader[1:], source...)...)
	command.WaitDelay = time.Second
	told, err := command.Output()
	name, _, _ := strings.Cut(strings.TrimSpace(string(told)), " ")
	if err != nil || !pictureName.MatchString(name) {
		return ""
	}
	return name
}

// write puts a picture into the folder, by a name that goes by what is in it.
func (p *pictures) write(picture *image.NRGBA) (string, error) {
	size := picture.Rect.Size()
	name := fmt.Sprintf("%x-%dx%d.png", sha256.Sum256(picture.Pix), size.X, size.Y)
	path := filepath.Join(p.folder, name)
	if _, err := os.Stat(path); err == nil {
		now := time.Now()
		return name, os.Chtimes(path, now, now)
	}
	if err := os.MkdirAll(p.folder, 0o700); err != nil {
		return "", err
	}
	var data strings.Builder
	if err := png.Encode(&data, picture); err != nil {
		return "", err
	}
	return name, whole.Write(path, []byte(data.String()), 0o600)
}

// tidy deletes the PNGs that are not among those in use. The newest stay, as their notice may
// not have been told of them yet.
func (p *pictures) tidy(used map[string]bool, now time.Time) {
	entries, _ := os.ReadDir(p.folder)
	for _, entry := range entries {
		facts, err := entry.Info()
		if err != nil || used[entry.Name()] || !entry.Type().IsRegular() || now.Sub(facts.ModTime()) < time.Minute ||
			!pictureName.MatchString(entry.Name()) && !strings.HasSuffix(entry.Name(), ".part") {
			continue
		}
		os.Remove(filepath.Join(p.folder, entry.Name()))
	}
}

// smaller returns the picture so that it fits in the size it is shown at. Each point is the mean
// of those that it takes the place of.
func (p *points) smaller() *image.NRGBA {
	width, height := p.width, p.height
	if longest := max(width, height); longest > side {
		width, height = max(1, width*side/longest), max(1, height*side/longest)
	}
	found := image.NewNRGBA(image.Rect(0, 0, width, height))
	for y := range height {
		top, bottom := y*p.height/height, max(y*p.height/height+1, (y+1)*p.height/height)
		for x := range width {
			left, right := x*p.width/width, max(x*p.width/width+1, (x+1)*p.width/width)
			copy(found.Pix[found.PixOffset(x, y):], p.mean(left, right, top, bottom))
		}
	}
	return found
}

// mean returns the red, green, blue and opacity of a part of the picture together. What cannot be
// seen has no part in the colour.
func (p *points) mean(left, right, top, bottom int) []byte {
	var sum [3]int
	opacity := 0
	for y := top; y < bottom; y++ {
		for x := left; x < right; x++ {
			at := p.data[y*p.stride+x*p.channels:]
			alpha := 255
			if p.channels == 4 {
				alpha = int(at[3])
			}
			opacity += alpha
			for i := range sum {
				sum[i] += int(at[i]) * alpha
			}
		}
	}
	if opacity == 0 {
		return make([]byte, 4)
	}
	return []byte{byte(sum[0] / opacity), byte(sum[1] / opacity), byte(sum[2] / opacity),
		byte(opacity / ((right - left) * (bottom - top)))}
}
