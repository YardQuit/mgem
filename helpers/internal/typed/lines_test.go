// SPDX-License-Identifier: GPL-3.0-or-later

package typed

import (
	"bytes"
	"encoding/json"
	"io"
	"reflect"
	"slices"
	"strings"
	"testing"
	"testing/iotest"
	"unicode/utf8"
)

func TestFields(t *testing.T) {
	for line, want := range map[string]map[string]any{
		`{"id":3,"answer":"a\"\\\/\b\f\n\r\t\u00e5\uD83D\ude00","question":""}`: {
			"id": 3, "answer": []byte("a\"\\/\b\f\n\r\tå😀"), "question": []byte{}},
		" {\t\"a\" : true , \"b\":false,\"c\" :null, \"d\":-7 }\r": {"a": true, "b": false, "c": nil, "d": -7},
		`{}`:              {},
		`{"a":1,"a":"b"}`: {"a": []byte("b")},
	} {
		if got, ok := Fields([]byte(line)); !ok || !reflect.DeepEqual(got, want) {
			t.Errorf("%s: %q, %v", line, got, ok)
		}
	}
	for _, line := range []string{
		"", "{", "}", "[]", `"a"`, "1", `{"a"}`, `{"a":}`, `{"a":1`, `{"a":1,}`, `{,}`, `{"a":1}}`, `{"a":1} x`, `{"a":"b}`, `{"a":"b\`,
		`{"a":"\x"}`, `{"a":"\u12"}`, `{"a":"\u12g4"}`, "{\"a\":\"\\u\x1000\x10\"}", `{"a":"\ud800"}`, `{"a":"\ud800\u0041"}`, `{"a":"\ude00"}`,
		"{\"a\":\"\xff\"}", "{\"a\":\"\t\"}", `{"a":[1]}`, `{"a":{}}`, `{"a":1.0}`, `{"a":1e3}`, `{"a":01}`, `{"a":+1}`, `{"a":yes}`,
		`{"a":99999999999999999999}`, `{a:1}`, `{"a":1 2}`, `{"a" 1}`,
	} {
		if got, ok := Fields([]byte(line)); ok {
			t.Errorf("%s: %q", line, got)
		}
	}
}

// What is understood is what Go's own library understands.
func FuzzFields(f *testing.F) {
	f.Add([]byte(`{"id":3,"answer":"a\"\u00e5\ud83d\ude00","question":"","refuse":true,"x":null}`))
	f.Add([]byte(`{ "dark" : false }`))
	f.Fuzz(func(t *testing.T, line []byte) {
		var want map[string]any
		reader := json.NewDecoder(bytes.NewReader(bytes.Clone(line)))
		reader.UseNumber()
		wrong := reader.Decode(&want)
		got, ok := Fields(line)
		if !ok {
			return
		}
		if wrong != nil || len(got) != len(want) {
			t.Fatalf("%q, but %v", got, wrong)
		}
		for name, value := range got {
			switch value := value.(type) {
			case []byte:
				if !utf8.Valid(value) || want[name] != string(value) {
					t.Fatalf("%s: %q, not %q", name, value, want[name])
				}
			case int:
				if number, err := want[name].(json.Number).Int64(); err != nil || number != int64(value) {
					t.Fatalf("%s: %d, not %v", name, value, want[name])
				}
			default:
				if want[name] != value {
					t.Fatalf("%s: %v, not %v", name, value, want[name])
				}
			}
		}
	})
}

func TestListen(t *testing.T) {
	input := "one\n\ntwo\n" + strings.Repeat("x", 100) + "\nthree\n" + strings.Repeat("y", 31) + "\n" + strings.Repeat("z", 32) + "\nlast\nno end"
	want := []string{"one", "", "two", "too long", "three", strings.Repeat("y", 31), "too long", "last"}
	for name, in := range map[string]io.Reader{
		"at once": strings.NewReader(input), "byte by byte": iotest.OneByteReader(strings.NewReader(input)),
		"half": iotest.HalfReader(strings.NewReader(input)), "an end with data": iotest.DataErrReader(strings.NewReader(input)),
	} {
		room := make([]byte, 32)
		var got []string
		Listen(in, room, func(line []byte) {
			if line == nil {
				got = append(got, "too long")
				return
			}
			got = append(got, string(line))
			if slices.Contains(line, 0) {
				t.Errorf("%s: %q was wiped too soon", name, line)
			}
		})
		if !slices.Equal(got, want) {
			t.Errorf("%s: %q", name, got)
		}
		if !bytes.Equal(room, make([]byte, 32)) {
			t.Errorf("%s: %q was left", name, room)
		}
	}
}

// parts gives one part with each Read, and calls before first.
type parts struct {
	left   []string
	before func()
}

func (p *parts) Read(into []byte) (int, error) {
	p.before()
	if len(p.left) == 0 {
		return 0, io.EOF
	}
	n := copy(into, p.left[0])
	p.left = p.left[1:]
	return n, nil
}

// By the time more is read nothing of the lines before it is there.
func TestLinesAreWiped(t *testing.T) {
	room := make([]byte, 64)
	in := &parts{left: []string{"first secret\nsecond ", "secret\nx", "\n"}}
	in.before = func() {
		want := map[int]string{3: "", 2: "second ", 1: "x", 0: ""}[len(in.left)]
		if got := string(bytes.TrimRight(room, "\x00")); got != want {
			t.Errorf("%q was there, not %q", got, want)
		}
	}
	Listen(in, room, func([]byte) {})
}
