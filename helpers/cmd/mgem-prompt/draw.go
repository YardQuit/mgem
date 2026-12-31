// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"fmt"
	"strconv"
	"strings"
	"time"
	"unicode"
	"unicode/utf8"
)

// part is a piece of the prompt in one colour: "red", "green", "yellow", "blue", "purple", "cyan", "white" or,
// empty, that of other text.
type part struct {
	Text   string `json:"text"`
	Colour string `json:"colour"`
	Bold   bool   `json:"bold"`
}

type line []part

var codes = map[string]int{"red": 31, "green": 32, "yellow": 33, "blue": 34, "purple": 35, "cyan": 36, "white": 37}

// A command that took at least this long is told of.
const slow = 2 * time.Second

// How many characters of a name from outside are shown.
const longest = 200

// add appends a part. Every part goes through here, so no text from outside can tell a terminal to do anything,
// turn the order of what is read around, or be longer than a screen.
func (l *line) add(colour string, bold bool, text string) {
	var found strings.Builder
	count := 0
	for _, r := range text {
		if count++; count > longest {
			found.WriteRune('…')
			break
		}
		// The two joiners are a part of how some languages and signs are written.
		if r == utf8.RuneError || unicode.In(r, unicode.Cc, unicode.Cf, unicode.Zl, unicode.Zp, unicode.Co) &&
			r != '\u200c' && r != '\u200d' && r != '\uf126' {
			r = '?'
		}
		found.WriteRune(r)
	}
	*l = append(*l, part{found.String(), colour, bold})
}

// plain appends text in the usual colour.
func (l *line) plain(text string) { l.add("", false, text) }

// layout puts the facts in lines, as the settings have them.
func layout(s settings, f facts) []line {
	var tags line
	between := func() {
		if len(tags) > 0 {
			tags.plain("  ")
		}
	}
	if f.container != "" {
		tags.add("yellow", true, f.container)
		tags.plain(" [" + f.kind + "]")
	}
	if f.sudo {
		between()
		tags.add("red", true, "sudo")
		tags.plain(" privileges")
	}
	if f.remote != "" {
		between()
		tags.add("blue", true, "remote")
		tags.plain(" shell on ")
		tags.add("", true, f.remote)
	}

	var place line
	place.add("cyan", true, f.folder)
	if f.readOnly {
		place.add("red", true, " [read-only]")
	}
	place.repository(f.repo)
	if s.took && f.took >= slow {
		place.plain(" took ")
		place.add("yellow", true, spelled(f.took))
	}

	sign := "green"
	if f.status != 0 {
		sign = "red"
	}
	// An empty line sets a prompt of two lines off from what is above it.
	if s.lines == 1 {
		if len(tags) > 0 {
			tags.plain("  ")
		}
		one := append(tags, place...)
		one.plain(" ")
		one.add(sign, true, "❯")
		one.plain(" ")
		return []line{one}
	}
	lines := []line{{}}
	if len(tags) > 0 {
		lines = append(lines, tags)
	}
	var last line
	last.add(sign, true, "❯")
	last.plain(" ")
	return append(lines, place, last)
}

// repository appends what is told of one, or nothing for nil.
func (l *line) repository(r *repository) {
	if r == nil {
		return
	}
	l.plain(" on ")
	switch {
	case r.branch == "":
		l.add("blue", true, "\uf126 HEAD")
		if len(r.commit) >= 7 {
			l.add("", true, " ("+r.commit[:7]+")")
		}
	case r.upstream != "":
		l.add("blue", true, "\uf126 "+r.branch+":"+strings.Replace(r.upstream, "/", "-", 1))
	default:
		l.add("blue", true, "\uf126 "+r.branch)
	}
	type sign struct {
		colour, mark string
		count        int
	}
	var signs line
	for _, s := range []sign{
		{"red", "!", r.conflicted}, {"red", "-", r.deleted}, {"yellow", "~", r.renamed},
		{"yellow", "*", r.modified}, {"green", "+", r.staged}, {"white", "%", r.untracked},
		{"purple", ">", r.ahead}, {"purple", "<", r.behind}, {"blue", "$", r.stashed},
	} {
		if r.counted && s.count > 0 {
			signs.add(s.colour, false, s.mark+strconv.Itoa(s.count))
		}
	}
	if r.counted && r.upstream != "" && r.ahead == 0 && r.behind == 0 {
		signs.add("green", true, "=")
	}
	if r.late {
		signs = nil
		signs.add("white", false, "...")
	}
	for i, s := range signs {
		if i == 0 {
			l.plain(" [")
		} else {
			l.plain(" ")
		}
		*l = append(*l, s)
	}
	if len(signs) > 0 {
		l.plain("]")
	}
	if r.state != "" {
		l.add("", true, " ("+r.state+")")
	}
}

// spelled writes a time of a second or more, such as "1m 5s".
func spelled(took time.Duration) string {
	seconds := int(took / time.Second)
	switch {
	case seconds < 60:
		return fmt.Sprintf("%ds", seconds)
	case seconds < 3600:
		return fmt.Sprintf("%dm %ds", seconds/60, seconds%60)
	}
	return fmt.Sprintf("%dh %dm", seconds/3600, seconds/60%60)
}

// terminal writes the lines for Readline: each line begins with a space, and what takes no room on the screen
// stands between the bytes 1 and 2.
func terminal(lines []line) string {
	var found strings.Builder
	for i, l := range lines {
		if i > 0 {
			found.WriteByte('\n')
		}
		if len(l) > 0 {
			found.WriteByte(' ')
		}
		for _, p := range l {
			code := []string{}
			if p.Bold {
				code = append(code, "1")
			}
			if number, ok := codes[p.Colour]; ok {
				code = append(code, strconv.Itoa(number))
			}
			if len(code) == 0 {
				found.WriteString(p.Text)
				continue
			}
			fmt.Fprintf(&found, "\x01\x1b[%sm\x02%s\x01\x1b[0m\x02", strings.Join(code, ";"), p.Text)
		}
	}
	return found.String()
}
