// SPDX-License-Identifier: GPL-3.0-or-later

package film

import (
	"cmp"
	"image"
	"image/color"
	"slices"
)

// A picture of a GIF has 256 colours at most. One of them stands for "as before". Most pictures of a
// desktop have fewer, and are exact. In others the colours of flat areas are exact, and the rest, such
// as a photograph, shares what is left, with a fine pattern where a colour lies between two.
const (
	mostColours = 255
	// mostFlat is how many colours of flat areas are kept as they are, at most.
	mostFlat = 128
	// flatShare is which part of the pixels a flat colour has at least.
	flatShare = 4096
)

// painter finds the colours for one picture after another. It keeps its memory between them.
type painter struct {
	index []uint8
	exact table
	cells [1 << 15]cell
	near  [1 << 15]int16
}

// picture returns a part of a picture in at most 256 colours. Where it is like the one before, it can
// be seen through, unless it is the first.
func (p *painter) picture(before, now []uint32, width int, part image.Rectangle, first bool) *image.Paletted {
	out := &image.Paletted{Pix: p.index[:part.Dx()*part.Dy()], Stride: part.Dx(), Rect: part}
	rows := func(do func(before, now []uint32, out []uint8, y int)) {
		for y := part.Min.Y; y < part.Max.Y; y++ {
			from, to := y*width+part.Min.X, y*width+part.Max.X
			row := out.Pix[(y-part.Min.Y)*out.Stride:]
			if first {
				do(nil, now[from:to], row, y)
			} else {
				do(before[from:to], now[from:to], row, y)
			}
		}
	}
	colours, few := p.all(rows)
	if !few {
		colours = p.shared(rows)
	}
	for _, one := range colours {
		out.Palette = append(out.Palette, color.RGBA{uint8(one >> 16), uint8(one >> 8), uint8(one), 255})
	}
	through := uint8(len(colours))
	if !first {
		out.Palette = append(out.Palette, color.RGBA{})
	}
	rows(func(before, now []uint32, out []uint8, y int) {
		last, place := uint32(1<<24), uint8(0)
		for x, one := range now {
			if before != nil && before[x] == one {
				out[x] = through
				continue
			}
			if one != last {
				last = one
				if at, known := p.exact.find(one); known {
					place = uint8(at)
				} else {
					place, last = p.nearest(one, x, y, colours), 1<<24
				}
			}
			out[x] = place
		}
	})
	return out
}

// eachRow calls a function for each row of the part, with its pixels before and now. Those before are
// nil in the first picture.
type eachRow func(func(before, now []uint32, out []uint8, y int))

// all returns the colours of all pixels that have changed, when they are few enough.
func (p *painter) all(rows eachRow) ([]uint32, bool) {
	p.exact.clear()
	few := true
	rows(func(before, now []uint32, _ []uint8, _ int) {
		last := uint32(1 << 24)
		for x, one := range now {
			if !few {
				return
			}
			if one == last || before != nil && before[x] == one {
				continue
			}
			last = one
			p.exact.add(one, 1)
			few = len(p.exact.colours) <= mostColours
		}
	})
	return p.exact.colours, few
}

// cell is a little cube of colours that lie close to each other: how many pixels have one of them, and
// the sum of each part of these.
type cell struct{ count, red, green, blue uint64 }

func cellOf(red, green, blue uint32) uint32 { return red>>3<<10 | green>>3<<5 | blue>>3 }

func parts(one uint32) (red, green, blue uint32) {
	return one >> 16 & 0xff, one >> 8 & 0xff, one & 0xff
}

// shared returns 255 colours for a picture that has more. The first of them are in the table exact.
func (p *painter) shared(rows eachRow) []uint32 {
	// A pixel like the one beside it is in a flat area, most likely. Few in a photograph are.
	p.exact.clear()
	changed := 0
	rows(func(before, now []uint32, _ []uint8, _ int) {
		for x := 1; x < len(now); x++ {
			if before != nil && before[x] == now[x] {
				continue
			}
			changed++
			if now[x] == now[x-1] {
				p.exact.add(now[x], 1)
			}
		}
	})
	flat := p.exact.most(mostFlat, changed/flatShare+2)
	p.exact.clear()
	for _, one := range flat {
		p.exact.add(one, 1)
	}
	clear(p.cells[:])
	rows(func(before, now []uint32, _ []uint8, _ int) {
		last, known := uint32(1<<24), false
		for x, one := range now {
			if before != nil && before[x] == one {
				continue
			}
			if one != last {
				last = one
				_, known = p.exact.find(one)
			}
			if !known {
				red, green, blue := parts(one)
				c := &p.cells[cellOf(red, green, blue)]
				c.count++
				c.red, c.green, c.blue = c.red+uint64(red), c.green+uint64(green), c.blue+uint64(blue)
			}
		}
	})
	for at := range p.near {
		p.near[at] = -1
	}
	return append(slices.Clone(flat), means(p.cells[:], mostColours-len(flat))...)
}

// pattern says how much is added to a colour at each place, so that two colours beside each other look
// like one between them. It stays where it is from picture to picture, and so does not flicker.
var pattern = [4][4]int32{{-4, 0, -3, 1}, {2, -2, 3, -1}, {-3, 2, -4, 1}, {4, -1, 3, -2}}

// nearest returns the place among the colours of the one that is to stand for this one at x and y.
func (p *painter) nearest(one uint32, x, y int, colours []uint32) uint8 {
	red, green, blue := parts(one)
	by := pattern[y&3][x&3]
	shift := func(value uint32) uint32 { return uint32(min(max(int32(value)+by, 0), 255)) }
	at := cellOf(shift(red), shift(green), shift(blue))
	if p.near[at] < 0 {
		// The middle of the cell stands for all in it.
		red, green, blue := at>>10<<3|4, at>>5&31<<3|4, at&31<<3|4
		best := uint32(1 << 31)
		for place, other := range colours {
			if far := distance(red, green, blue, other); far < best {
				best, p.near[at] = far, int16(place)
			}
		}
	}
	return uint8(p.near[at])
}

// distance says how different a colour looks from another, by weights for what the eye sees most.
func distance(red, green, blue, other uint32) uint32 {
	r, g, b := parts(other)
	return 3*(red-r)*(red-r) + 6*(green-g)*(green-g) + (blue-b)*(blue-b)
}

// box is some of the cells, which get one colour together.
type box struct {
	cells []uint32
	count uint64
	// spread is how far its cells are apart in the direction in which that is most, and shift where that
	// direction is in the number of a cell.
	spread, shift uint32
}

func newBox(all []cell, cells []uint32) box {
	b := box{cells: cells}
	for _, one := range cells {
		b.count += all[one].count
	}
	for _, shift := range []uint32{10, 5, 0} {
		least, most := uint32(31), uint32(0)
		for _, one := range cells {
			value := one >> shift & 31
			least, most = min(least, value), max(most, value)
		}
		if most-least > b.spread {
			b.spread, b.shift = most-least, shift
		}
	}
	return b
}

// means returns at most this many colours for the pixels that are counted in the cells. It cuts the box
// that has the most pixels and the widest spread in two, again and again, and takes the mean of each.
func means(all []cell, most int) []uint32 {
	var used []uint32
	for at := range all {
		if all[at].count > 0 {
			used = append(used, uint32(at))
		}
	}
	if len(used) == 0 {
		return nil
	}
	boxes := []box{newBox(all, used)}
	for len(boxes) < most {
		place, best := -1, uint64(0)
		for at, one := range boxes {
			if worth := one.count * uint64(one.spread*one.spread); worth > best {
				place, best = at, worth
			}
		}
		if place < 0 {
			break
		}
		one := boxes[place]
		slices.SortFunc(one.cells, func(a, b uint32) int { return cmp.Compare(a>>one.shift&31, b>>one.shift&31) })
		half, cut := uint64(0), 0
		for cut < len(one.cells)-1 && half < one.count/2 {
			half += all[one.cells[cut]].count
			cut++
		}
		cut = max(cut, 1)
		boxes[place] = newBox(all, one.cells[:cut])
		boxes = append(boxes, newBox(all, one.cells[cut:]))
	}
	found := make([]uint32, 0, len(boxes))
	for _, one := range boxes {
		var sum cell
		for _, at := range one.cells {
			c := all[at]
			sum.red, sum.green, sum.blue = sum.red+c.red, sum.green+c.green, sum.blue+c.blue
		}
		half := one.count / 2
		found = append(found, uint32((sum.red+half)/one.count<<16|(sum.green+half)/one.count<<8|
			(sum.blue+half)/one.count))
	}
	return found
}

// table counts colours. What comes when it is full is left out.
type table struct {
	// slots has the place of a colour in the lists, and one more, or 0.
	slots   [1 << 14]uint16
	colours []uint32
	counts  []uint32
}

const fullTable = 1 << 13

func (t *table) clear() {
	clear(t.slots[:])
	t.colours, t.counts = t.colours[:0], t.counts[:0]
}

// slot returns where a colour is in the table, or where it would be.
func (t *table) slot(one uint32) uint32 {
	at := one * 0x9e3779b1 >> 18
	for t.slots[at] != 0 && t.colours[t.slots[at]-1] != one {
		at = (at + 1) & (1<<14 - 1)
	}
	return at
}

func (t *table) add(one, count uint32) {
	at := t.slot(one)
	if t.slots[at] == 0 {
		if len(t.colours) == fullTable {
			return
		}
		t.colours, t.counts = append(t.colours, one), append(t.counts, 0)
		t.slots[at] = uint16(len(t.colours))
	}
	t.counts[t.slots[at]-1] += count
}

// find returns the place of a colour in the list, and whether it is there.
func (t *table) find(one uint32) (int, bool) {
	at := t.slots[t.slot(one)]
	return int(at) - 1, at != 0
}

// most returns the colours that were counted most, but none that was counted less often than least.
func (t *table) most(number, least int) []uint32 {
	places := make([]int, 0, len(t.colours))
	for at := range t.colours {
		if int(t.counts[at]) >= least {
			places = append(places, at)
		}
	}
	slices.SortFunc(places, func(a, b int) int {
		return cmp.Or(cmp.Compare(t.counts[b], t.counts[a]), cmp.Compare(t.colours[a], t.colours[b]))
	})
	found := make([]uint32, 0, number)
	for _, at := range places[:min(len(places), number)] {
		found = append(found, t.colours[at])
	}
	return found
}
