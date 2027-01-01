// SPDX-License-Identifier: GPL-3.0-or-later

package dbus

import (
	"bytes"
	"encoding/binary"
	"encoding/json"
	"strings"
	"testing"
)

// read returns what encoding/json makes of a list.
func read(t testing.TB, text string) []any {
	in := json.NewDecoder(strings.NewReader(text))
	in.UseNumber()
	var values []any
	if err := in.Decode(&values); err != nil {
		t.Fatal(err)
	}
	return values
}

func TestPlainThereAndBack(t *testing.T) {
	for _, one := range []struct{ signature, sent, back string }{
		{"", `[]`, `[]`},
		{"sbi", `["räksmörgås", true, -5]`, `["räksmörgås",true,-5]`},
		{"ynqiuxtd", `[255, -32768, 65535, -1, 4294967295, -9007199254740993, 18446744073709551615, 0.5]`,
			`[255,-32768,65535,-1,4294967295,-9007199254740993,18446744073709551615,0.5]`},
		{"og", `["/a/b", "a{sv}"]`, `["/a/b","a{sv}"]`},
		{"asau", `[[], [1, 2]]`, `[[],[1,2]]`},
		// Firewalld's zones, and a connection of NetworkManager's with lists of dictionaries after an odd start.
		{"a{sv}", `[{"ports": ["a(ss)", [["80", "tcp"], ["1-9", "udp"]]], "target": ["s", "default"]}]`,
			`[{"ports":[["80","tcp"],["1-9","udp"]],"target":"default"}]`},
		{"ya{sa{sv}}ua{sv}", `[1, {"ipv4": {"data": ["aa{sv}", [{"prefix": ["u", 24]}, {"x": ["t", 7]}]],
			"ssid": ["ay", [67, 97]]}}, 1, {}]`,
			`[1,{"ipv4":{"data":[{"prefix":24},{"x":7}],"ssid":[67,97]}},1,{}]`},
		{"v(y(xs))", `[["v", ["ad", [1.5]]], [1, [2, "b"]]]`, `[[1.5],[1,[2,"b"]]]`},
	} {
		body, err := Arguments(one.signature, read(t, one.sent))
		if err != nil {
			t.Errorf("%s: %v", one.signature, err)
			continue
		}
		data := marshalled(t, &Message{Type: MethodReturn, Serial: 1, replySerial: 2, Body: body})
		m, err := readMessage(bytes.NewReader(data), maxBody, nil, nil)
		if err != nil || m.Signature != one.signature {
			t.Errorf("%s: %+v, %v", one.signature, m, err)
			continue
		}
		values, err := m.Plain()
		back, _ := json.Marshal(values)
		if err != nil || string(back) != one.back {
			t.Errorf("%s: got %s, %v, not %s", one.signature, back, err, one.back)
		}
	}
}

// The same as Go's own types are sent, so that the two directions cannot agree on something else.
func TestWhatWasReadIsSentOn(t *testing.T) {
	sent := read(t, `[[255, -32768, 65535, -1, 4294967295, -9007199254740993, 18446744073709551615, 1e300],
		[["*.png", 0], ["image/png", 1]], {"a": 0.1}]`)
	const signature = "(ynqiuxtd)a(su)a{sd}"
	body, err := Arguments(signature, sent)
	if err != nil {
		t.Fatal(err)
	}
	first := marshalled(t, &Message{Type: MethodReturn, Serial: 1, Body: body})
	m, err := readMessage(bytes.NewReader(first), maxBody, nil, nil)
	if err != nil {
		t.Fatal(err)
	}
	values, err := m.Plain()
	if err != nil {
		t.Fatal(err)
	}
	body, err = Arguments(signature, values)
	if err != nil {
		t.Fatal(err)
	}
	if again := marshalled(t, &Message{Type: MethodReturn, Serial: 1, Body: body}); !bytes.Equal(again, first) {
		t.Errorf("got %q, not %q", again, first)
	}
	for _, wrong := range []struct {
		kind  string
		value any
	}{{"y", uint32(256)}, {"u", int32(-1)}, {"i", 1.5}, {"s", uint32(1)}, {"u", true}} {
		if _, err := Arguments(wrong.kind, []any{wrong.value}); err == nil {
			t.Errorf("%v was taken as %q", wrong.value, wrong.kind)
		}
	}
}

func TestPlainIsSentAsOtherValuesAre(t *testing.T) {
	body, err := Arguments("asa{sv}q", read(t, `[["a", "bcd"], {"name": ["s", "b"]}, 3]`))
	if err != nil {
		t.Fatal(err)
	}
	got := marshalled(t, &Message{Type: MethodReturn, Serial: 1, Body: body})
	plain := []any{[]string{"a", "bcd"}, Dict{"name": "b"}, uint16(3)}
	want := marshalled(t, &Message{Type: MethodReturn, Serial: 1, Body: plain})
	if !bytes.Equal(got, want) {
		t.Errorf("got %q, not %q", got, want)
	}
}

func TestArgumentsThatCannotBeSent(t *testing.T) {
	deep := strings.Repeat("[\"v\", ", 80) + `["s", ""]` + strings.Repeat("]", 80)
	for _, one := range [][2]string{
		{"s", `[]`}, {"s", `["a", "b"]`}, {"", `["a"]`}, {"s", `[1]`}, {"i", `["1"]`}, {"b", `[0]`},
		{"u", `[-1]`}, {"y", `[256]`}, {"i", `[1.5]`}, {"s", `["a\u0000b"]`}, {"o", `["no path"]`}, {"as", `["a"]`}, {"as", `[{"a": "b"}]`},
		{"a{sv}", `[["a"]]`},
		{"a{sv}", `[{"a": "b"}]`}, {"a{us}", `[{"1": "b"}]`}, {"v", `["a"]`}, {"v", `[["ss", "a"]]`}, {"v", `[["", "a"]]`},
		{"(ss)", `[["a"]]`}, {"(s)", `[["a", "b"]]`}, {"a", `[[]]`}, {"z", `["a"]`}, {"h", `[1]`},
		{"(s", `[["a"]]`}, {"a{s}", `[{"a": 1}]`},
		{"s", `[null]`}, {"v", "[" + deep + "]"}, {"a{us}", `[{}]`}, {"a{s}", `[{}]`}, {"a{}", `[{}]`},
		// The length of a variant's type is sent in one byte.
		{"v", `[["(` + strings.Repeat("y", 300) + `)", [0` + strings.Repeat(", 0", 299) + `]]]`},
	} {
		if body, err := Arguments(one[0], read(t, one[1])); err == nil {
			t.Errorf("%s as %q: %v", one[1], one[0], body)
		}
	}
}

func TestAnswersThatCannotBeRead(t *testing.T) {
	deep := strings.Repeat("\x01v\x00", 80) + "\x01y\x00\x05"
	for _, one := range [][2]string{
		{"v", deep}, {"a{}", "\x08\x00\x00\x00\x00\x00\x00\x00aaaaaaaa"}, {"a{s}", "\x00\x00\x00\x00\x00\x00\x00\x00"},
	} {
		m := &Message{Signature: one[0], data: []byte(one[1]), order: binary.LittleEndian}
		if values, err := m.Plain(); err == nil {
			t.Errorf("%q of %q: %v", one[0], one[1], values)
		}
	}
}

func FuzzPlain(f *testing.F) {
	for _, one := range [][2]string{
		{"a{sa{sv}}", `[{"a": {"b": ["aay", [[1]]]}}]`}, {"(sv)d", `[["a", ["as", ["b"]]], 1]`},
	} {
		body, err := Arguments(one[0], read(f, one[1]))
		if err != nil {
			f.Fatal(err)
		}
		var data encoder
		for _, value := range body {
			data.value(value)
		}
		f.Add(one[0], data.Bytes())
	}
	f.Add("a()", []byte{8, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0})
	f.Add("d", []byte{0, 0, 0, 0, 0, 0, 0xf8, 0x7f})
	f.Fuzz(func(t *testing.T, signature string, data []byte) {
		for rest := signature; rest != ""; {
			end := typeEnd(rest)
			if end == 0 {
				return
			}
			rest = rest[end:]
		}
		m := &Message{Signature: signature, data: data, order: binary.LittleEndian}
		if values, err := m.Plain(); err == nil {
			if _, err := json.Marshal(values); err != nil {
				t.Errorf("%q of %q: %v", signature, data, err)
			}
		}
	})
}
