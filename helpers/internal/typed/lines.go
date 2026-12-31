// SPDX-License-Identifier: GPL-3.0-or-later

package typed

import (
	"bytes"
	"io"
	"strconv"
	"unicode/utf16"
	"unicode/utf8"
)

// Listen hands each whole line of the input to heard, until the input ends. The line is in the
// room and wiped as soon as heard returns. For one that does not fit heard gets nil.
func Listen(in io.Reader, room []byte, heard func(line []byte)) {
	defer clear(room)
	filled, tooLong := 0, false
	for {
		n, err := in.Read(room[filled:])
		filled += n
		start := 0
		for {
			length := Find(room[start:filled], '\n')
			if length < 0 {
				break
			}
			// The end of one that did not fit is no line.
			if !tooLong {
				heard(room[start : start+length])
			}
			tooLong = false
			start += length + 1
		}
		rest := filled - start
		Move(room, room[start:filled])
		clear(room[rest:filled])
		filled = rest
		if filled == len(room) {
			if !tooLong {
				heard(nil)
			}
			clear(room)
			filled, tooLong = 0, true
		}
		if err != nil {
			return
		}
	}
}

// Fields returns what the JSON object on a line has, each a text as []byte, a whole number as int,
// a bool or nil. It reports false for a line that is anything else. The texts are made within the
// line itself, so that no copy of a password is left behind, as encoding/json would.
func Fields(line []byte) (map[string]any, bool) {
	r := reader{data: line}
	found := map[string]any{}
	r.expect('{')
	for more := r.next() != '}'; more && !r.bad; {
		name := string(r.text())
		r.expect(':')
		found[name] = r.value()
		if more = r.next() == ','; more {
			r.at++
		}
	}
	r.expect('}')
	r.next()
	return found, !r.bad && r.at == len(r.data)
}

// reader goes through a line. After something wrong bad stays true, and what it returns is of no use.
type reader struct {
	data []byte
	at   int
	bad  bool
}

// next passes over blanks and returns the byte that follows, or 0 at the end.
func (r *reader) next() byte {
	for ; r.at < len(r.data); r.at++ {
		switch r.data[r.at] {
		case ' ', '\t', '\r':
		default:
			return r.data[r.at]
		}
	}
	return 0
}

func (r *reader) expect(b byte) {
	if r.next() != b {
		r.bad = true
		return
	}
	r.at++
}

func (r *reader) value() any {
	if r.next() == '"' {
		return r.text()
	}
	length := bytes.IndexAny(r.data[r.at:], ",} \t\r")
	if length < 0 {
		r.bad = true
		return nil
	}
	word := r.data[r.at : r.at+length]
	r.at += length
	switch string(word) {
	case "true", "false":
		return word[0] == 't'
	case "null":
		return nil
	}
	number, err := strconv.Atoi(string(word))
	if err != nil || strconv.Itoa(number) != string(word) {
		r.bad = true
	}
	return number
}

// text reads a text and writes what its signs stand for over it, which is never longer.
func (r *reader) text() []byte {
	r.expect('"')
	start, end := r.at, r.at
	for r.at < len(r.data) && !r.bad {
		b := r.data[r.at]
		r.at++
		switch {
		case b == '"':
			return r.data[start:end]
		case b < ' ':
			r.bad = true
		case b == '\\':
			end += utf8.EncodeRune(r.data[end:], r.sign())
		default:
			letter, size := utf8.DecodeRune(r.data[r.at-1:])
			r.bad = letter == utf8.RuneError && size == 1
			Move(r.data[end:], r.data[r.at-1:r.at-1+size])
			r.at += size - 1
			end += size
		}
	}
	r.bad = true
	return nil
}

// sign reads what follows a backslash. Half of a letter that takes two is wrong.
func (r *reader) sign() rune {
	if r.at == len(r.data) {
		r.bad = true
		return 0
	}
	b := r.data[r.at]
	r.at++
	if b != 'u' {
		signs, meanings := `"\/bfnrt`, "\"\\/\b\f\n\r\t"
		if at := bytes.IndexByte([]byte(signs), b); at >= 0 {
			return rune(meanings[at])
		}
		r.bad = true
		return 0
	}
	letter := r.hex()
	if !utf16.IsSurrogate(letter) {
		return letter
	}
	if bytes.HasPrefix(r.data[r.at:], []byte(`\u`)) {
		r.at += 2
		if whole := utf16.DecodeRune(letter, r.hex()); whole != utf8.RuneError {
			return whole
		}
	}
	r.bad = true
	return 0
}

// hex reads the four figures of a letter's number.
func (r *reader) hex() rune {
	var number rune
	for range 4 {
		figure := -1
		if r.at < len(r.data) {
			figure = bytes.IndexByte([]byte("0123456789abcdef"), r.data[r.at]|0x20)
			// What is no letter does not become a figure by that.
			if r.data[r.at] < '0' {
				figure = -1
			}
		}
		if figure < 0 {
			r.bad = true
			return 0
		}
		number = number<<4 | rune(figure)
		r.at++
	}
	return number
}
