// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"fmt"
	"strings"
	"unicode"
	"unicode/utf8"
)

// The listing as text for a person to read.

// asText returns the whole listing, ending in a line break.
func (l listing) asText() string {
	var rows [][]string
	for _, drive := range l.Drives {
		for _, volume := range drive.Volumes {
			rows = append(rows, volume.row())
		}
	}
	volumes := table(rows)
	var text strings.Builder
	text.WriteString("Drives\n")
	for _, drive := range l.Drives {
		fmt.Fprintf(&text, "\n  %s\n", drive.heading())
		text.WriteString(strings.Join(volumes[:len(drive.Volumes)], ""))
		volumes = volumes[len(drive.Volumes):]
	}
	if len(l.Drives) == 0 {
		text.WriteString("\n  None found.\n")
	}
	text.WriteString("\nMount points\n\n")
	rows = nil
	for _, point := range l.MountPoints {
		rows = append(rows, point.row())
	}
	text.WriteString(strings.Join(table(rows), ""))
	if len(l.MountPoints) == 0 {
		text.WriteString("  None.\n")
	}
	return text.String()
}

// inUnits returns a number of bytes in the units drives are sold by, such as 2.0 TB.
func inUnits(bytes uint64) string {
	if bytes < 1000 {
		return fmt.Sprintf("%d bytes", bytes)
	}
	value, units := float64(bytes)/1000, []string{"kB", "MB", "GB", "TB"}
	// From 999.95 on, one digit after the point would round to 1000.0.
	for value >= 999.95 && len(units) > 1 {
		value, units = value/1000, units[1:]
	}
	return fmt.Sprintf("%.1f %s", value, units[0])
}

func (d drive) heading() string {
	name := d.Name
	if name == "" {
		name = "Without a name"
	}
	words := []string{clean(name), inUnits(d.Size)}
	if d.Spinning {
		words = append(words, "hard disk")
	}
	if d.Removable {
		words = append(words, "removable")
	}
	return strings.Join(words, ", ")
}

func (v volume) row() []string {
	content := v.Content
	switch {
	case v.Encryption == locked:
		content = "encrypted"
	case v.Encryption == unlocked && content == "":
		content = "encrypted, unlocked"
	case v.Encryption == unlocked:
		content += ", encrypted"
	case content == "":
		content = "nothing recognised"
	}
	state := "not mounted"
	switch {
	case v.System:
		state = "this system"
	case len(v.MountedAt) > 0:
		places := make([]string, len(v.MountedAt))
		for i, place := range v.MountedAt {
			places[i] = clean(place)
		}
		state = "mounted on " + strings.Join(places, ", ")
	case v.Encryption == locked:
		state = "locked"
	}
	return []string{clean(v.Device), inUnits(v.Size), clean(content), clean(v.Label), state}
}

func (p mountPoint) row() []string {
	said := map[state]string{mounted: "mounted", unused: "not in use", missing: "expected, but missing"}[p.State]
	note := ""
	if p.State != mounted && !p.Marker {
		note = "no " + markers[0] + " file"
	}
	return []string{clean(p.Path), said, note}
}

// steers reports whether a character could move about on a terminal or turn the order of what
// is read there: a control character, a line or paragraph separator, or a mark of direction.
func steers(r rune) bool {
	return unicode.In(r, unicode.Cc, unicode.Zl, unicode.Zp, unicode.Bidi_Control)
}

// clean returns text from a drive or a file, with nothing in it that could steer the terminal.
func clean(text string) string {
	return strings.Map(func(r rune) rune {
		if steers(r) {
			return utf8.RuneError
		}
		return r
	}, text)
}

// table returns the rows as lines with their columns lined up, indented by four. Columns without
// any text are left out.
func table(rows [][]string) []string {
	var widths []int
	for _, row := range rows {
		widths = append(widths, make([]int, len(row)-len(widths))...)
		for column, cell := range row {
			widths[column] = max(widths[column], utf8.RuneCountInString(cell))
		}
	}
	lines := make([]string, len(rows))
	for i, row := range rows {
		line := "  "
		for column, cell := range row {
			if widths[column] > 0 {
				line += fmt.Sprintf("  %-*s", widths[column], cell)
			}
		}
		lines[i] = strings.TrimRightFunc(line, unicode.IsSpace) + "\n"
	}
	return lines
}
