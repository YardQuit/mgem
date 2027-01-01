// SPDX-License-Identifier: GPL-3.0-or-later

// Package shown makes text from elsewhere fit to be shown.
package shown

import (
	"fmt"
	"strings"
	"unicode"
	"unicode/utf8"
)

// maxMarks is how many signs may sit on one letter.
const maxMarks = 3

// blank has the letters that count as such and yet cannot be seen.
const blank = "\u034f\u115f\u1160\u2800\u3164\uffa0"

// Text returns a text from elsewhere as it can be shown, with at most so many letters on at
// most so many lines. Letters that cannot be seen, or that turn the direction of the text, are
// left out. Markup stays as it stands: it is text.
func Text(text string, letters, lines int) string {
	// What is far too long is not looked at as a whole.
	if most := 8 * letters; len(text) > most {
		text = text[:most]
	}
	breaks := strings.NewReplacer("\r\n", "\n", "\r", "\n", "\u2028", "\n", "\u2029", "\n")
	text = breaks.Replace(strings.ToValidUTF8(text, ""))
	var kept []string
	for line := range strings.SplitSeq(text, "\n") {
		line = visible(line)
		// One empty line parts two texts, and more do not part them better.
		if line != "" || len(kept) > 0 && kept[len(kept)-1] != "" {
			kept = append(kept, line)
		}
	}
	cut := false
	if len(kept) > lines {
		kept[lines-1] = strings.Join(kept[lines-1:min(len(kept), lines+20)], " ")
		kept = kept[:lines]
		// On a single line all of them go on as far as there is room.
		cut = lines > 1
	}
	whole := strings.TrimSpace(strings.Join(kept, "\n"))
	if utf8.RuneCountInString(whole) > letters {
		whole, cut = string([]rune(whole)[:letters-1]), true
	}
	if cut {
		whole = strings.TrimSpace(whole) + "…"
	}
	return whole
}

// longestName is how many bytes the name of a file can have.
const longestName = 255

// FileName returns the last part of a path or a name from elsewhere as the name of a file, or nothing where that is
// none. Letters that cannot be seen, or that turn the direction of the text, are left out, and spaces are single. A name
// that is too long loses its middle, so that the ending that tells its kind stays.
func FileName(path string) string {
	name := path[strings.LastIndexByte(path, '/')+1:]
	name = strings.Map(func(r rune) rune {
		switch {
		case unicode.IsSpace(r):
			return ' '
		case !unicode.IsPrint(r), strings.ContainsRune(blank, r):
			return -1
		}
		return r
	}, strings.ToValidUTF8(name, ""))
	name = strings.Join(strings.Fields(name), " ")
	if name == "." || name == ".." {
		return ""
	}
	return fitted(name, "")
}

// Numbered returns the name of a file with a number before its ending, for one whose own name is taken.
func Numbered(name string, number int) string {
	return fitted(name, fmt.Sprintf(" (%d)", number))
}

// fitted returns a name with more before its ending, and as much of its stem as there is room for.
func fitted(name, more string) string {
	end := ""
	if dot := strings.LastIndexByte(name, '.'); dot > 0 && len(name)-dot <= 21 {
		end = name[dot:]
	}
	stem := strings.TrimSuffix(name, end)
	if room := longestName - len(more) - len(end); len(stem) > room {
		stem = strings.ToValidUTF8(stem[:room], "")
	}
	return stem + more + end
}

// Seen reports whether a letter can be seen: a space is, and one that only turns the text or
// joins others is not.
func Seen(r rune) bool {
	return !strings.ContainsRune(blank, r) && unicode.In(r, unicode.L, unicode.M, unicode.N, unicode.P, unicode.S, unicode.Zs)
}

// visible returns a line without what cannot be seen in it, and with single spaces.
func visible(line string) string {
	marks := 0
	line = strings.Map(func(r rune) rune {
		if unicode.IsMark(r) {
			marks++
		} else {
			marks = 0
		}
		switch {
		case unicode.IsSpace(r):
			return ' '
		case marks > maxMarks, !Seen(r):
			return -1
		}
		return r
	}, line)
	return strings.Join(strings.Fields(line), " ")
}
