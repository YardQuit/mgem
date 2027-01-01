// SPDX-License-Identifier: GPL-3.0-or-later

package dbus

import (
	"bytes"
	"encoding/binary"
	"reflect"
	"strings"
	"testing"
)

func marshalled(t testing.TB, m *Message) []byte {
	data, err := m.marshal()
	if err != nil {
		t.Fatal(err)
	}
	return data
}

func sample() *Message {
	return &Message{
		Type: MethodCall, Serial: 7, Path: "/org/mgem/pairing", Interface: "org.bluez.Agent1",
		Member: "DisplayPasskey", Destination: ":1.5", Sender: ":1.2",
		Body: []any{ObjectPath("/org/bluez/hci0/dev_AA"), uint32(1234), uint16(3)},
	}
}

func TestRoundTrip(t *testing.T) {
	for _, m := range []*Message{
		sample(),
		{Type: MethodReturn, Serial: 1, replySerial: 9},
		{Type: Error, Serial: 2, replySerial: 9, ErrorName: "a.b.C", Body: []any{"no, räksmörgås"}},
		{Type: MethodReturn, Serial: 3, Body: []any{"before", []string{"a", "", "bcdef"}, uint32(1)}},
		{Type: MethodReturn, Serial: 4, Body: []any{uint32(0), Dict{"result": uint32(2), "name": "a"}}},
		{Type: MethodReturn, Serial: 5, Body: []any{Dict{}, "after"}},
	} {
		got, err := readMessage(bytes.NewReader(marshalled(t, m)), maxBody, nil, nil)
		if err != nil {
			t.Fatal(err)
		}
		want := *m
		want.Signature, want.data, want.order = got.Signature, got.data, got.order
		if !reflect.DeepEqual(got, &want) {
			t.Errorf("got %+v, not %+v", got, &want)
		}
	}
}

// The bytes of a call to Hello as the specification gives them, so that the two directions
// cannot agree on something else.
func TestBytesOfHello(t *testing.T) {
	got := marshalled(t, &Message{Type: MethodCall, Serial: 1, Path: "/a", Member: "Hi"})
	want := "l\x01\x00\x01\x00\x00\x00\x00\x01\x00\x00\x00\x1b\x00\x00\x00" +
		"\x01\x01o\x00\x02\x00\x00\x00/a\x00\x00\x00\x00\x00\x00" +
		"\x03\x01s\x00\x02\x00\x00\x00Hi\x00" + "\x00\x00\x00\x00\x00"
	if string(got) != want {
		t.Errorf("got %q, not %q", got, want)
	}
}

func TestBigEndian(t *testing.T) {
	data := "B\x02\x00\x01\x00\x00\x00\x04\x00\x00\x00\x01\x00\x00\x00\x0f" +
		"\x05\x01u\x00\x00\x00\x00\x05" + "\x08\x01g\x00\x01u\x00\x00" + "\x00\x00\x00\x2a"
	m, err := readMessage(strings.NewReader(data), maxBody, nil, nil)
	if err != nil {
		t.Fatal(err)
	}
	if m.replySerial != 5 || !reflect.DeepEqual(m.Body, []any{uint32(42)}) {
		t.Errorf("got %+v", m)
	}
}

// field is one header field as it stands on the wire.
type field struct {
	code      byte
	signature string
	value     func(e *encoder)
}

func text(code byte, signature, value string) field {
	return field{code, signature, func(e *encoder) { e.string(value) }}
}

// raw returns a signal with exactly these fields and this body.
func raw(body []byte, fields ...field) []byte {
	var f encoder
	for _, one := range fields {
		f.align(8)
		f.WriteByte(one.code)
		f.signature(one.signature)
		one.value(&f)
	}
	var out encoder
	out.Write([]byte{'l', byte(Signal), 0, 1})
	out.uint32(uint32(len(body)))
	out.uint32(1)
	out.uint32(uint32(f.Len()))
	out.Write(f.Bytes())
	out.align(8)
	out.Write(body)
	return out.Bytes()
}

// after reads what comes first of data and a good message behind it.
func after(data []byte) (*Message, error) {
	good := &Message{Type: Signal, Serial: 99, Path: "/next", Member: "Next"}
	next, err := good.marshal()
	if err != nil {
		return nil, err
	}
	return readMessage(bytes.NewReader(append(bytes.Clone(data), next...)), maxBody, nil, nil)
}

var (
	path      = text(fieldPath, "o", "/a")
	member    = text(fieldMember, "s", "Member")
	signature = field{fieldSignature, "g", func(e *encoder) { e.signature("u") }}
)

// What is wrong within a message is left aside, and the one behind it is read.
func TestLeftAside(t *testing.T) {
	good := marshalled(t, sample())
	replaced := func(old, new string) []byte { return bytes.Replace(good, []byte(old), []byte(new), 1) }
	// The last string ends one byte before the fields do, so that the padding stays as long.
	overrun := raw(nil, path, text(fieldMember, "s", "Membe"))
	if binary.LittleEndian.Uint32(overrun[12:])%8 == 1 {
		t.Fatal("the padding would change")
	}
	overrun[12]--
	// Nothing is wrong with it but its size.
	var long encoder
	long.string(strings.Repeat("a", maxBody))
	beyond := raw(long.Bytes(), path, field{fieldSignature, "g", func(e *encoder) { e.signature("s") }})
	for name, data := range map[string][]byte{
		"a body beyond the limit":   beyond,
		"fields beyond the limit":   raw(nil, text(fieldPath, "o", "/"+strings.Repeat("a", maxHeader)), member),
		"fields that overrun":       overrun,
		"field 0":                   raw(nil, path, field{0, "", func(*encoder) {}}),
		"a field twice":             raw(nil, path, member, member),
		"a field of the wrong type": raw(nil, path, text(fieldMember, "o", "/a")),
		"an unknown field cut off":  raw(nil, path, field{100, "s", func(e *encoder) { e.uint32(1000) }}),
		"a path that is none":       replaced("/org/mgem", "/org//gem"),
		"a name with a NUL":         replaced("DisplayPasskey", "Display\x00asskey"),
		"a name that is not UTF-8":  replaced("DisplayPasskey", "Display\xffasskey"),
		"padding that is not zero":  replaced("Agent1\x00\x00", "Agent1\x00\x01"),
		"a body shorter than told":  raw(nil, path, signature),
		"a body with more in it":    raw(make([]byte, 8), path, signature),
	} {
		if bytes.Equal(data, good) {
			t.Errorf("%s: nothing was changed", name)
		}
		m, err := after(data)
		if err != nil || m.Member != "Next" {
			t.Errorf("%s: got %+v, %v", name, m, err)
		}
	}
}

func TestUnknownFieldsAreSkipped(t *testing.T) {
	for name, one := range map[string]field{
		"a number":  {10, "u", func(e *encoder) { e.uint32(7) }},
		"a string":  text(100, "s", "x"),
		"a variant": {200, "v", func(e *encoder) { e.signature("y"); e.WriteByte(1) }},
		"a struct": {11, "(yxs)", func(e *encoder) {
			e.align(8)
			e.WriteByte(1)
			e.align(8)
			e.Write(make([]byte, 8))
			e.string("x")
		}},
		"an array": {12, "a(sv)", func(e *encoder) {
			e.uint32(3)
			e.align(8)
			e.Write([]byte{1, 2, 3})
		}},
	} {
		m, err := after(raw(nil, path, one, text(fieldSender, "s", ":1.7")))
		if err != nil || m.Sender != ":1.7" {
			t.Errorf("%s: got %+v, %v", name, m, err)
		}
	}
}

// The rest of a message that is read past includes the padding after its fields.
func TestTooLargeWithPadding(t *testing.T) {
	for name, data := range map[string][]byte{
		"a body":  raw(make([]byte, maxBody+1), path, member),
		"a field": raw([]byte("body"), text(fieldPath, "o", "/"+strings.Repeat("a", maxHeader)), member),
	} {
		if binary.LittleEndian.Uint32(data[12:])%8 == 0 {
			t.Fatalf("%s: there is no padding", name)
		}
		if m, err := after(data); err != nil || m.Member != "Next" {
			t.Errorf("%s: got %+v, %v", name, m, err)
		}
	}
}

// Types inside each other, deeper than the specification allows, are not followed.
func TestDepth(t *testing.T) {
	variants := func(levels int) []byte {
		return raw(nil, path, field{100, "v", func(e *encoder) {
			for range levels {
				e.signature("v")
			}
			e.signature("y")
			e.WriteByte(0)
		}}, member)
	}
	for levels, kept := range map[int]bool{maxDepth - 1: true, maxDepth: false, 10 * maxDepth: false} {
		m, err := after(variants(levels))
		if err != nil || (m.Member == "Member") != kept {
			t.Errorf("%d levels: got %+v, %v", levels, m, err)
		}
	}
}

func TestSignaturesThatAreNone(t *testing.T) {
	for _, one := range []string{"", "a", "(", ")", "a)", "(a)", "ii", "z", strings.Repeat("v", 2)} {
		d := &decoder{data: make([]byte, 64), order: binary.LittleEndian}
		if d.skip(one, 0); d.err == nil {
			t.Errorf("%q was skipped", one)
		}
	}
}

// counted says how much was read of an endless stream.
type counted struct {
	start []byte
	read  int
}

func (c *counted) Read(p []byte) (int, error) {
	clear(p)
	if c.read < len(c.start) {
		copy(p, c.start[c.read:])
	}
	c.read += len(p)
	return len(p), nil
}

// Only a start that does not say where the next message is ends the connection, at once.
func TestStreamCannotBeFollowed(t *testing.T) {
	good := marshalled(t, sample())
	changed := func(at int, with ...byte) []byte {
		data := bytes.Clone(good[:16])
		copy(data[at:], with)
		return data
	}
	long := func(at int, length uint32) []byte {
		return changed(at, binary.LittleEndian.AppendUint32(nil, length)...)
	}
	for name, start := range map[string][]byte{
		"no byte order":        changed(0, 'x'),
		"another protocol":     changed(3, 2),
		"no serial":            changed(8, 0, 0, 0, 0),
		"a body beyond all":    long(4, specMessage),
		"fields beyond all":    long(12, specFields+1),
		"both lengths at most": long(4, 0xffffffff),
	} {
		stream := &counted{start: start}
		if _, err := readMessage(stream, maxBody, nil, nil); err != errStream || stream.read != 16 {
			t.Errorf("%s: %v after %d bytes", name, err, stream.read)
		}
	}
	for _, data := range [][]byte{nil, good[:len(good)-1], raw(make([]byte, maxBody+1))[:1000]} {
		if m, err := readMessage(bytes.NewReader(data), maxBody, nil, nil); err == nil {
			t.Errorf("cut off, and yet %+v", m)
		}
	}
}

func TestOtherTypesAreNotDecoded(t *testing.T) {
	data := marshalled(t, &Message{Type: Signal, Serial: 1, Body: []any{uint32(1)}})
	data = bytes.Replace(data, []byte("\x01u\x00"), []byte("\x01h\x00"), 1)
	m, err := readMessage(bytes.NewReader(data), maxBody, nil, nil)
	if err != nil || m.Body != nil || m.Signature != "h" {
		t.Errorf("got %+v, %v", m, err)
	}
}

func TestNotSent(t *testing.T) {
	for _, value := range []any{"a\x00b", "a\xffb", ObjectPath("a/b"), ObjectPath("/a/"), ObjectPath("/a-b"), 1} {
		if _, err := (&Message{Type: MethodReturn, Body: []any{value}}).marshal(); err == nil {
			t.Errorf("%q was sent", value)
		}
	}
}

func TestSocketPath(t *testing.T) {
	for address, want := range map[string]string{
		"unix:path=/run/dbus/system_bus_socket":  "/run/dbus/system_bus_socket",
		"tcp:host=x;unix:guid=1,abstract=/tmp/a": "@/tmp/a",
		"tcp:host=x,port=1":                      "",
		"":                                       "",
	} {
		if got, err := socketPath(address); got != want || (err == nil) == (want == "") {
			t.Errorf("%q: %q, %v", address, got, err)
		}
	}
}

// sendable reports whether a helper can write these arguments; it reads more types than that.
func sendable(body []any) bool {
	for _, v := range body {
		switch v.(type) {
		case string, ObjectPath, uint32, uint16, []string:
		default:
			return false
		}
	}
	return true
}

func FuzzReadMessage(f *testing.F) {
	f.Add(marshalled(f, sample()))
	f.Add(raw(nil, path, member, field{11, "(ya{sv})", func(e *encoder) { e.WriteByte(1) }}))
	f.Add(marshalled(f, &Message{Type: Error, Serial: 1, replySerial: 2, ErrorName: "a.b", Body: []any{"text"}}))
	f.Add(raw(asked(), path, member, signed("a{ss}a(sa{sv})v")))
	f.Fuzz(func(t *testing.T, data []byte) {
		m, err := readMessage(bytes.NewReader(data), maxBody, nil, nil)
		if err != nil || m.Body == nil || !sendable(m.Body) {
			return
		}
		// What was read can be written and reads the same.
		again, err := m.marshal()
		if err != nil {
			t.Fatalf("%+v: %v", m, err)
		}
		back, err := readMessage(bytes.NewReader(again), maxBody, nil, nil)
		if len(again) <= maxBody && (err != nil || !reflect.DeepEqual(back.Body, m.Body) || back.Path != m.Path || back.Sender != m.Sender) {
			t.Fatalf("%+v became %+v, %v", m, back, err)
		}
	})
}

func signed(signature string) field {
	return field{fieldSignature, "g", func(e *encoder) { e.signature(signature) }}
}

// asked returns arguments of the types in which polkit says what is asked and who may allow it,
// put together by the specification: {"a": "b", "c": "d"}, a user with a number, and a variant.
func asked() []byte {
	var body, pairs, people, details encoder
	for _, one := range []string{"a", "c"} {
		pairs.align(8)
		pairs.string(one)
		pairs.string(string(one[0] + 1))
	}
	body.uint32(uint32(pairs.Len()))
	body.align(8)
	body.Write(pairs.Bytes())
	people.string("unix-user")
	details.string("uid")
	details.signature("u")
	details.uint32(1000)
	people.uint32(uint32(details.Len()))
	people.align(8)
	people.Write(details.Bytes())
	body.uint32(uint32(people.Len()))
	body.align(8)
	body.Write(people.Bytes())
	body.signature("s")
	body.string("1")
	return body.Bytes()
}

func TestTypesOfPolkit(t *testing.T) {
	person := Detailed{Kind: "unix-user", Details: Dict{"uid": uint32(1000)}}
	m, err := after(raw(asked(), path, member, signed("a{ss}a(sa{sv})v")))
	want := []any{map[string]string{"a": "b", "c": "d"}, []Detailed{person}, "1"}
	if err != nil || !reflect.DeepEqual(m.Body, want) {
		t.Errorf("got %+v, %v", m, err)
	}
	// Who the agent is for, as it is sent.
	sent := &Message{Type: MethodCall, Serial: 1, Path: "/a", Member: "M", Body: []any{"x", person, "y"}}
	if m, err = readMessage(bytes.NewReader(marshalled(t, sent)), maxBody, nil, nil); err != nil || m.Signature != "s(sa{sv})s" {
		t.Fatalf("got %+v, %v", m, err)
	}
	// Of a struct outside a list the arguments are not read here, so its bytes are compared with a list's.
	var list, alone encoder
	list.uint32(0)
	list.align(8)
	if _, err := alone.value(person); err != nil {
		t.Fatal(err)
	}
	list.Write(alone.Bytes())
	data := list.Bytes()
	binary.LittleEndian.PutUint32(data, uint32(alone.Len()))
	if m, err = after(raw(data, path, member, signed("a(sa{sv})"))); err != nil || !reflect.DeepEqual(m.Body, []any{[]Detailed{person}}) {
		t.Errorf("got %+v, %v", m, err)
	}
	for _, value := range []any{"a\x00", 1, Objects{}} {
		if err := new(encoder).variant(value); err == nil {
			t.Errorf("%q was written", value)
		}
	}
}

func TestDictionaryThatSaysAThingTwice(t *testing.T) {
	data := bytes.Replace(asked(), []byte("c\x00"), []byte("a\x00"), 1)
	if m, err := after(raw(data, path, member, signed("a{ss}a(sa{sv})v"))); err != nil || m.Member != "Next" {
		t.Errorf("got %+v, %v", m, err)
	}
}

// The arguments of one that is not wanted are not looked at, so they cannot be wrong either.
func TestNotWanted(t *testing.T) {
	data := append(raw([]byte("no string"), path, member, signed("s")), marshalled(t, sample())...)
	stream := bytes.NewReader(data)
	wanted := func(m *Message) bool { return m.Member != "Member" || m.Signature != "s" }
	if m, err := readMessage(stream, maxBody, nil, wanted); err != nil || m.Member != "Member" || m.Body != nil {
		t.Errorf("got %+v, %v", m, err)
	}
	if m, err := readMessage(stream, maxBody, nil, wanted); err != nil || len(m.Body) != 3 {
		t.Errorf("got %+v, %v", m, err)
	}
}

// A call as programs make it to show a notice, put together by the specification.
func TestTypesOfANotice(t *testing.T) {
	var body, hints encoder
	entry := func(name, kind string, value func()) {
		hints.align(8)
		hints.string(name)
		hints.signature(kind)
		value()
	}
	entry("urgency", "y", func() { hints.WriteByte(2) })
	entry("resident", "b", func() { hints.uint32(1) })
	entry("deep", "a{sv}", func() { hints.uint32(0); hints.align(8) })
	entry("far", "x", func() { hints.align(8); hints.Write(make([]byte, 8)) })
	entry("image-data", "(iiibiiay)", func() {
		hints.align(8)
		for _, one := range []uint32{1, 1, 4, 1, 8, 4, 4} {
			hints.uint32(one)
		}
		hints.WriteString("rgba")
	})
	body.uint32(0xffffffff)
	if _, err := body.value([]string{"default", "Open"}); err != nil {
		t.Fatal(err)
	}
	body.uint32(uint32(hints.Len()))
	body.align(8)
	// The entries were aligned from a start at a multiple of 8.
	body.Write(hints.Bytes())
	m, err := readMessage(bytes.NewReader(raw(body.Bytes(), path, field{fieldSignature, "g",
		func(e *encoder) { e.signature("iasa{sv}") }})), maxBody, nil, nil)
	want := []any{int32(-1), []string{"default", "Open"}, Dict{
		"urgency": byte(2), "resident": true, "deep": nil, "far": nil,
		"image-data": []any{int32(1), int32(1), int32(4), true, int32(8), int32(4), []byte("rgba")},
	}}
	if err != nil || !reflect.DeepEqual(m.Body, want) {
		t.Errorf("got %#v, %v", m, err)
	}
}

func TestArraysThatLie(t *testing.T) {
	array := func(kind string, length uint32, data string) []byte {
		var body encoder
		body.uint32(length)
		body.WriteString(data)
		return raw(body.Bytes(), path, field{fieldSignature, "g", func(e *encoder) { e.signature(kind) }})
	}
	for name, data := range map[string][]byte{
		"longer than the message": array("as", 1000, "\x01\x00\x00\x00a\x00"),
		"longer than any":         array("ay", 0xffffffff, "a"),
		"ends within a string":    array("as", 5, "\x01\x00\x00\x00a\x00"),
		"too many items":          array("as", 8*(maxItems+1), strings.Repeat("\x00\x00\x00\x00\x00\x00\x00\x00", maxItems+1)),
		"a truth that is 2":       array("b", 2, ""),
	} {
		if m, err := after(data); err != nil || m.Member != "Next" {
			t.Errorf("%s: got %+v, %v", name, m, err)
		}
	}
}

// Who made a call that is too large is told, and the next message is read.
func TestTooLargeIsRefused(t *testing.T) {
	var refused []*Message
	data := append(raw(make([]byte, 100), path, member, text(fieldSender, "s", ":1.7")), marshalled(t, sample())...)
	m, err := readMessage(bytes.NewReader(data), 99, func(m *Message) { refused = append(refused, m) }, nil)
	if err != nil || m.Member != "DisplayPasskey" || len(refused) != 1 || refused[0].Sender != ":1.7" || refused[0].Body != nil {
		t.Errorf("got %+v, %v, refused %+v", m, err, refused)
	}
}

// objectsBody puts together what GetManagedObjects answers, by the specification: one object
// with one interface and these properties.
func objectsBody(properties func(entry func(name, kind string, value func(*encoder)))) []byte {
	array := func(e *encoder, content func()) {
		e.uint32(0)
		at := e.Len() - 4
		e.align(8)
		start := e.Len()
		content()
		binary.LittleEndian.PutUint32(e.Bytes()[at:], uint32(e.Len()-start))
	}
	var e encoder
	array(&e, func() {
		e.align(8)
		e.string("/org/a")
		array(&e, func() {
			e.align(8)
			e.string("org.example.Block")
			array(&e, func() {
				properties(func(name, kind string, value func(*encoder)) {
					e.align(8)
					e.string(name)
					e.signature(kind)
					value(&e)
				})
			})
		})
	})
	return e.Bytes()
}

// byteArrays writes an array of arrays of bytes.
func byteArrays(e *encoder, arrays ...string) {
	e.uint32(0)
	at := e.Len() - 4
	start := e.Len()
	for _, one := range arrays {
		e.uint32(uint32(len(one)))
		e.WriteString(one)
	}
	binary.LittleEndian.PutUint32(e.Bytes()[at:], uint32(e.Len()-start))
}

func objectsMessage(body []byte) []byte {
	return raw(body, path, member, field{fieldSignature, "g", func(e *encoder) { e.signature("a{oa{sa{sv}}}") }})
}

func TestObjects(t *testing.T) {
	body := objectsBody(func(entry func(string, string, func(*encoder))) {
		entry("Size", "t", func(e *encoder) { e.align(8); e.Write(binary.LittleEndian.AppendUint64(nil, 1<<40)) })
		entry("MountPoints", "aay", func(e *encoder) { byteArrays(e, "/a\x00", "", "/bc\x00") })
		entry("Configuration", "a(sa{sv})", func(e *encoder) { e.uint32(0); e.align(8) })
		entry("Device", "ay", func(e *encoder) { e.uint32(2); e.WriteString("d\x00") })
	})
	m, err := after(objectsMessage(body))
	want := []any{Objects{"/org/a": {"org.example.Block": {
		"Size": uint64(1 << 40), "MountPoints": [][]byte{[]byte("/a\x00"), {}, []byte("/bc\x00")},
		"Configuration": nil, "Device": []byte("d\x00"),
	}}}}
	if err != nil || !reflect.DeepEqual(m.Body, want) {
		t.Errorf("got %#v, %v", m, err)
	}
}

// Arrays inside arrays may each be within the limit and still hold too much together.
func TestTooManyElements(t *testing.T) {
	for arrays, kept := range map[int]bool{maxElements/maxItems - 1: true, maxElements/maxItems + 1: false} {
		body := objectsBody(func(entry func(string, string, func(*encoder))) {
			for range arrays {
				entry("x", "aay", func(e *encoder) { byteArrays(e, make([]string, maxItems-1)...) })
			}
			for range arrays {
				entry("y", "y", func(e *encoder) { e.WriteByte(1) })
			}
		})
		if len(body) > maxBody {
			t.Fatal("the body is over the limit by its size")
		}
		m, err := after(objectsMessage(body))
		if err != nil || (m.Member == "Member") != kept {
			t.Errorf("%d arrays: got %v, %v", arrays, m.Member, err)
		}
	}
}

func FuzzObjects(f *testing.F) {
	f.Add(objectsBody(func(entry func(string, string, func(*encoder))) {
		entry("Size", "t", func(e *encoder) { e.align(8); e.Write(make([]byte, 8)) })
		entry("MountPoints", "aay", func(e *encoder) { byteArrays(e, "/a\x00") })
		entry("Drive", "o", func(e *encoder) { e.string("/") })
		entry("Deep", "v", func(e *encoder) { e.signature("a{sv}"); e.uint32(0); e.align(8) })
	}))
	f.Fuzz(func(t *testing.T, body []byte) {
		if len(body) > maxBody {
			return
		}
		m := &Message{Signature: "a{oa{sa{sv}}}"}
		if err := m.decodeBody(body, binary.LittleEndian); err == nil {
			if _, ok := m.Body[0].(Objects); !ok {
				t.Fatalf("got %#v", m.Body)
			}
		}
	})
}
