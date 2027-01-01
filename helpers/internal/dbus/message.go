// SPDX-License-Identifier: GPL-3.0-or-later

package dbus

import (
	"bytes"
	"encoding/binary"
	"errors"
	"fmt"
	"io"
	"strings"
	"unicode/utf8"
)

// Type says what a message is.
type Type byte

// The types of message.
const (
	MethodCall Type = iota + 1
	MethodReturn
	Error
	Signal
)

// noReplyExpected is the flag of a call whose caller waits for nothing.
const noReplyExpected = 1

// MayAsk is the flag of a call for which polkit may ask the person for a password.
const MayAsk = 4

// ObjectPath is the path of an object on the bus.
type ObjectPath string

// Message is one message on the bus.
type Message struct {
	Type   Type
	Flags  byte
	Serial uint32
	// Answers is the number that Conn.Call returned for the call that this message is the
	// answer to, and 0 for every message that answers none.
	Answers uint32
	// replySerial is what the sender claims to answer. Only Conn.Read can tell whether it does.
	replySerial uint32
	Path        ObjectPath
	Interface   string
	Member      string
	ErrorName   string
	Destination string
	Sender      string
	// Signature gives the types of the arguments as they arrived.
	Signature string
	// Body holds the arguments as string, ObjectPath, uint32, uint64, uint16, int32, bool, byte,
	// []byte, [][]byte, []string, Dict and Objects, a variant as what is in it, a dictionary of
	// strings as map[string]string and a list of kinds with their details, a(sa{sv}), as []Detailed.
	// It is nil when one of them is of another type, so look at Signature before taking one, or use Plain.
	//
	// Those that can be sent are string, ObjectPath, uint32, int32, uint16, []string, Dict, Detailed and what
	// Arguments returns.
	Body []any

	// data is the body as it arrived, in this order of bytes, for Plain.
	data  []byte
	order binary.ByteOrder
}

// Detailed is a kind of thing with what there is to say about it, as polkit describes those who
// ask and those who may allow.
type Detailed struct {
	Kind    string
	Details Dict
}

// Dict is a dictionary of variants, as many calls take one for what more there is to say. A
// value has one of the types of Body but this and Objects, or is a []any for a struct of them.
// One of another type is nil.
type Dict map[string]any

// Objects is what GetManagedObjects of org.freedesktop.DBus.ObjectManager answers with: for
// each object, the properties of each of its interfaces.
type Objects map[ObjectPath]map[string]Dict

// Refusal is an error that came as the answer to a call, by its name on the bus and with what it says, if anything.
type Refusal struct{ Name, Text string }

func (r *Refusal) Error() string {
	if r.Text == "" {
		return "the bus answered with the error " + r.Name
	}
	return r.Name + ": " + r.Text
}

// Err returns what an error says, a *Refusal, or nil for a message that is none.
func (m *Message) Err() error {
	if m.Type != Error {
		return nil
	}
	refusal := &Refusal{Name: m.ErrorName}
	if len(m.Body) > 0 {
		refusal.Text = fmt.Sprint(m.Body[0])
	}
	return refusal
}

// Reply returns the answer to a call, or nil when its caller waits for none.
func (m *Message) Reply(body ...any) *Message {
	if m.Flags&noReplyExpected != 0 {
		return nil
	}
	return &Message{Type: MethodReturn, replySerial: m.Serial, Destination: m.Sender, Body: body}
}

// Refuse returns an error as the answer to a call, or nil when its caller waits for none.
func (m *Message) Refuse(name, text string) *Message {
	reply := m.Reply(text)
	if reply != nil {
		reply.Type, reply.ErrorName = Error, name
	}
	return reply
}

// The fields of a message's header, by their numbers in the specification.
const (
	fieldPath = iota + 1
	fieldInterface
	fieldMember
	fieldErrorName
	fieldReplySerial
	fieldDestination
	fieldSender
	fieldSignature
	fieldUnixFDs
)

// fieldTypes is the type that each header field must have.
var fieldTypes = [...]string{
	fieldPath: "o", fieldInterface: "s", fieldMember: "s", fieldErrorName: "s", fieldReplySerial: "u",
	fieldDestination: "s", fieldSender: "s", fieldSignature: "g", fieldUnixFDs: "u",
}

// What is kept of one message, unless a Conn is given another size for the body. A larger one
// is read past: any program on the computer may send one to a helper, and must not end it by
// that.
const (
	maxHeader = 64 << 10
	maxBody   = 1 << 20
)

// maxItems is how many strings or entries are taken of one array. Empty ones take up far more
// room here than on the bus.
const maxItems = 10000

// maxElements is how many are taken of all the arrays of one body together, since arrays
// inside arrays multiply.
const maxElements = 200000

// What the specification allows the fields of the header, and a whole message, to take up.
const (
	specFields  = 1 << 26
	specMessage = 1 << 27
)

// maxDepth is how deep the specification lets types stand inside each other.
const maxDepth = 64

var (
	// errMalformed is a message whose end is known, so that the next one can still be read.
	errMalformed = errors.New("malformed message from the bus")
	// errTooLarge is one with more in it than is kept. Its header has been read.
	errTooLarge = fmt.Errorf("%w: it is too large", errMalformed)
	// errStream is a start that does not say where the next message begins.
	errStream = errors.New("the stream from the bus cannot be followed")
)

// encoder writes values in the little-endian form, each at its own alignment.
type encoder struct{ bytes.Buffer }

func (e *encoder) align(n int) {
	for e.Len()%n != 0 {
		e.WriteByte(0)
	}
}

func (e *encoder) uint32(v uint32) {
	e.align(4)
	e.Write(binary.LittleEndian.AppendUint32(nil, v))
}

func (e *encoder) string(v string) {
	e.uint32(uint32(len(v)))
	e.WriteString(v)
	e.WriteByte(0)
}

func (e *encoder) signature(v string) {
	e.WriteByte(byte(len(v)))
	e.WriteString(v)
	e.WriteByte(0)
}

// value writes one argument and returns its type.
func (e *encoder) value(v any) (string, error) {
	switch v := v.(type) {
	case string:
		if !validString(v) {
			return "", errors.New("a string for the bus is not UTF-8 or has a NUL")
		}
		e.string(v)
		return "s", nil
	case ObjectPath:
		if !v.Valid() {
			return "", fmt.Errorf("not an object path: %q", string(v))
		}
		e.string(string(v))
		return "o", nil
	case uint32:
		e.uint32(v)
		return "u", nil
	case int32:
		e.uint32(uint32(v))
		return "i", nil
	case bool:
		var one uint32
		if v {
			one = 1
		}
		e.uint32(one)
		return "b", nil
	case uint16:
		e.align(2)
		e.Write(binary.LittleEndian.AppendUint16(nil, v))
		return "q", nil
	case []string:
		// Its length comes first and is not known yet. Strings are aligned as it is.
		var list encoder
		for _, one := range v {
			if _, err := list.value(one); err != nil {
				return "", err
			}
		}
		e.uint32(uint32(list.Len()))
		e.Write(list.Bytes())
		return "as", nil
	case Dict:
		// What is in it begins at a multiple of 8, as it will in e.
		var entries encoder
		for name, one := range v {
			entries.align(8)
			if _, err := entries.value(name); err != nil {
				return "", err
			}
			if err := entries.variant(one); err != nil {
				return "", err
			}
		}
		e.uint32(uint32(entries.Len()))
		e.align(8)
		e.Write(entries.Bytes())
		return "a{sv}", nil
	case Detailed:
		e.align(8)
		if _, err := e.value(v.Kind); err != nil {
			return "", err
		}
		if _, err := e.value(v.Details); err != nil {
			return "", err
		}
		return "(sa{sv})", nil
	case argument:
		return v.kind, e.plain(v.kind, v.value, 0)
	}
	return "", fmt.Errorf("no way to send a %T", v)
}

// variant writes a value after its type.
func (e *encoder) variant(v any) error {
	// The type comes first, and is known once the value has been written somewhere.
	kind, err := new(encoder).value(v)
	if err != nil {
		return err
	}
	e.signature(kind)
	_, err = e.value(v)
	return err
}

// marshal returns the bytes of a message, with the Signature that its Body gives.
func (m *Message) marshal() ([]byte, error) {
	var body encoder
	var signature strings.Builder
	for _, v := range m.Body {
		kind, err := body.value(v)
		if err != nil {
			return nil, err
		}
		signature.WriteString(kind)
	}

	var fields encoder
	// Each field is aligned to 8 bytes, and the list of them begins at byte 16.
	field := func(code byte, value string) {
		fields.align(8)
		fields.WriteByte(code)
		fields.signature(fieldTypes[code])
		switch fieldTypes[code] {
		case "g":
			fields.signature(value)
		default:
			fields.string(value)
		}
	}
	for _, f := range []struct {
		code  byte
		value string
	}{
		{fieldPath, string(m.Path)}, {fieldInterface, m.Interface}, {fieldMember, m.Member},
		{fieldErrorName, m.ErrorName}, {fieldDestination, m.Destination}, {fieldSender, m.Sender},
		{fieldSignature, signature.String()},
	} {
		if f.value != "" {
			field(f.code, f.value)
		}
	}
	if m.replySerial != 0 {
		fields.align(8)
		fields.WriteByte(fieldReplySerial)
		fields.signature("u")
		fields.uint32(m.replySerial)
	}

	var out encoder
	out.Write([]byte{'l', byte(m.Type), m.Flags, 1})
	out.uint32(uint32(body.Len()))
	out.uint32(m.Serial)
	out.uint32(uint32(fields.Len()))
	out.Write(fields.Bytes())
	out.align(8)
	out.Write(body.Bytes())
	return out.Bytes(), nil
}

// decoder reads values. The first thing wrong stays in err, and all after it reads as empty.
type decoder struct {
	data  []byte
	at    int
	order binary.ByteOrder
	// elements counts the items of all arrays that were read.
	elements int
	err      error
}

func (d *decoder) take(n int) []byte {
	if d.err != nil || n < 0 || n > len(d.data)-d.at {
		d.err = errMalformed
		return nil
	}
	d.at += n
	return d.data[d.at-n : d.at]
}

// align skips to a multiple of n. What is skipped must be zero.
func (d *decoder) align(n int) {
	for _, b := range d.take((n - d.at%n) % n) {
		if b != 0 {
			d.err = errMalformed
		}
	}
}

func (d *decoder) byte() byte {
	if b := d.take(1); b != nil {
		return b[0]
	}
	return 0
}

func (d *decoder) uint32() uint32 {
	d.align(4)
	if b := d.take(4); b != nil {
		return d.order.Uint32(b)
	}
	return 0
}

// text reads the bytes of a string of the given length and the NUL after them.
func (d *decoder) text(length int) string {
	b := d.take(length)
	if d.byte() != 0 || !validString(string(b)) {
		d.err = errMalformed
	}
	return string(b)
}

func (d *decoder) string() string { return d.text(int(d.uint32())) }

func (d *decoder) signature() string { return d.text(int(d.byte())) }

func (d *decoder) path() ObjectPath {
	p := ObjectPath(d.string())
	if !p.Valid() {
		d.err = errMalformed
	}
	return p
}

// typeEnd returns how much of a signature its first type takes, or 0 when it does not begin
// with a whole one.
func typeEnd(signature string) int {
	open := 0
	for i, c := range []byte(signature) {
		switch c {
		case 'a':
			continue
		case '(', '{':
			open++
		case ')', '}':
			open--
		}
		if open <= 0 {
			if open < 0 {
				return 0
			}
			return i + 1
		}
	}
	return 0
}

// alignment returns where a value of a type may begin.
func alignment(kind byte) int {
	switch kind {
	case 'y', 'g', 'v':
		return 1
	case 'n', 'q':
		return 2
	case 'x', 't', 'd', '(', '{':
		return 8
	}
	return 4
}

// skip passes over one value of the type that signature is.
func (d *decoder) skip(signature string, depth int) {
	if signature == "" || typeEnd(signature) != len(signature) || depth > maxDepth {
		d.err = errMalformed
		return
	}
	d.align(alignment(signature[0]))
	switch signature[0] {
	case 'y':
		d.take(1)
	case 'n', 'q':
		d.take(2)
	case 'b', 'i', 'u', 'h':
		d.take(4)
	case 'x', 't', 'd':
		d.take(8)
	case 's', 'o':
		d.string()
	case 'g':
		d.signature()
	case 'v':
		d.skip(d.signature(), depth+1)
	case 'a':
		// An array says how long it is, so what is in it need not be looked at.
		length := int(d.uint32())
		d.align(alignment(signature[1]))
		d.take(length)
	case '(', '{':
		for rest := signature[1 : len(signature)-1]; rest != "" && d.err == nil; {
			end := typeEnd(rest)
			if end == 0 {
				d.err = errMalformed
				return
			}
			d.skip(rest[:end], depth+1)
			rest = rest[end:]
		}
	default:
		d.err = errMalformed
	}
}

// readMessage reads the next message that is well formed and has a body no larger than limit.
// One with a larger body is handed to tooLarge without it, if that is not nil, and read past.
// Of one that wanted says no to, by its header, the body is not taken apart.
// After an error the stream cannot be followed, and the connection must be given up.
func readMessage(r io.Reader, limit int, tooLarge func(*Message), wanted func(*Message) bool) (*Message, error) {
	for {
		m, err := readOne(r, limit, wanted)
		if err == errTooLarge && m != nil && tooLarge != nil {
			tooLarge(m)
		}
		if !errors.Is(err, errMalformed) {
			return m, err
		}
	}
}

// readOne reads one message from the stream. It returns errMalformed for one that is to be
// left aside, with all of it read, and errTooLarge with the message for one that has only too
// large a body.
func readOne(r io.Reader, limit int, wanted func(*Message) bool) (*Message, error) {
	fixed := make([]byte, 16)
	if _, err := io.ReadFull(r, fixed); err != nil {
		return nil, err
	}
	var order binary.ByteOrder = binary.LittleEndian
	switch fixed[0] {
	case 'l':
	case 'B':
		order = binary.BigEndian
	default:
		return nil, errStream
	}
	m := &Message{Type: Type(fixed[1]), Flags: fixed[2], Serial: order.Uint32(fixed[8:])}
	bodyLength, fieldsLength := uint64(order.Uint32(fixed[4:])), uint64(order.Uint32(fixed[12:]))
	padded := (fieldsLength + 7) &^ 7
	if fixed[3] != 1 || m.Serial == 0 || fieldsLength > specFields || 16+padded+bodyLength > specMessage {
		return nil, errStream
	}
	if fieldsLength > maxHeader {
		if _, err := io.CopyN(io.Discard, r, int64(padded+bodyLength)); err != nil {
			return nil, err
		}
		return nil, errMalformed
	}
	kept := bodyLength
	if bodyLength > uint64(limit) {
		kept = 0
	}
	rest := make([]byte, padded+kept)
	if _, err := io.ReadFull(r, rest); err != nil {
		return nil, err
	}
	if _, err := io.CopyN(io.Discard, r, int64(bodyLength-kept)); err != nil {
		return nil, err
	}
	header := &decoder{data: append(fixed, rest[:padded]...), at: 16, order: order}
	if err := m.decodeFields(header, 16+int(fieldsLength)); err != nil {
		return nil, err
	}
	if kept < bodyLength {
		return m, errTooLarge
	}
	if wanted != nil && !wanted(m) {
		return m, nil
	}
	if err := m.decodeBody(rest[padded:], order); err != nil {
		return nil, err
	}
	return m, nil
}

// decodeFields fills in what the header's fields say, which end where end is.
func (m *Message) decodeFields(header *decoder, end int) error {
	var seen [len(fieldTypes)]bool
	for header.err == nil && header.at < end {
		header.align(8)
		code, signature := int(header.byte()), header.signature()
		// A field that is not known here is to be ignored, says the specification, and
		// dbus-broker passes such fields on.
		if code >= len(fieldTypes) {
			header.skip(signature, 0)
			continue
		}
		if code == 0 || seen[code] || signature != fieldTypes[code] {
			return errMalformed
		}
		seen[code] = true
		switch code {
		case fieldPath:
			m.Path = header.path()
		case fieldInterface:
			m.Interface = header.string()
		case fieldMember:
			m.Member = header.string()
		case fieldErrorName:
			m.ErrorName = header.string()
		case fieldDestination:
			m.Destination = header.string()
		case fieldSender:
			m.Sender = header.string()
		case fieldSignature:
			m.Signature = header.signature()
		case fieldReplySerial:
			m.replySerial = header.uint32()
		case fieldUnixFDs:
			header.uint32()
		}
	}
	if header.at != end {
		return errMalformed
	}
	header.align(8)
	return header.err
}

// decodeBody fills in Body when every argument is of a type that is known here.
func (m *Message) decodeBody(data []byte, order binary.ByteOrder) error {
	m.data, m.order = data, order
	d := &decoder{data: data, order: order}
	var body []any
	for rest := m.Signature; rest != ""; {
		end := typeEnd(rest)
		if !isKnown(rest[:end]) {
			return nil
		}
		body = append(body, d.value(rest[:end]))
		rest = rest[end:]
	}
	if d.err != nil || d.at != len(d.data) {
		return errMalformed
	}
	m.Body = body
	return nil
}

// isPlain reports whether value can read a type and that is no dictionary.
func isPlain(signature string) bool {
	switch signature {
	case "s", "o", "u", "t", "q", "i", "b", "y", "ay", "aay", "as":
		return true
	}
	return false
}

// isKnown reports whether value can read a type.
func isKnown(signature string) bool {
	switch signature {
	case "a{sv}", "a{ss}", "a(sa{sv})", "a{oa{sa{sv}}}", "v":
		return true
	}
	return isPlain(signature)
}

// value reads one value of a type that isKnown.
func (d *decoder) value(signature string) any {
	switch signature {
	case "s":
		return d.string()
	case "o":
		return d.path()
	case "u":
		return d.uint32()
	case "t":
		d.align(8)
		if b := d.take(8); b != nil {
			return d.order.Uint64(b)
		}
		return uint64(0)
	case "i":
		return int32(d.uint32())
	case "b":
		v := d.uint32()
		if v > 1 {
			d.err = errMalformed
		}
		return v == 1
	case "q":
		d.align(2)
		if b := d.take(2); b != nil {
			return d.order.Uint16(b)
		}
		return uint16(0)
	case "y":
		return d.byte()
	case "ay":
		return d.take(int(d.uint32()))
	case "aay":
		var list [][]byte
		d.items(4, func() { list = append(list, d.take(int(d.uint32()))) })
		return list
	case "as":
		var list []string
		d.items(4, func() { list = append(list, d.string()) })
		return list
	case "a{sv}":
		return d.dict()
	case "v":
		return d.variant()
	case "a{ss}":
		dict := map[string]string{}
		d.items(8, func() {
			d.align(8)
			name := d.string()
			if _, again := dict[name]; again {
				d.err = errMalformed
			}
			dict[name] = d.string()
		})
		return dict
	case "a(sa{sv})":
		var list []Detailed
		d.items(8, func() {
			d.align(8)
			list = append(list, Detailed{Kind: d.string(), Details: d.dict()})
		})
		return list
	}
	objects := Objects{}
	d.items(8, func() {
		d.align(8)
		path := d.path()
		interfaces := map[string]Dict{}
		d.items(8, func() {
			d.align(8)
			name := d.string()
			interfaces[name] = d.dict()
		})
		objects[path] = interfaces
	})
	return objects
}

// dict reads a dictionary of variants.
func (d *decoder) dict() Dict {
	dict := Dict{}
	d.items(8, func() {
		d.align(8)
		name := d.string()
		dict[name] = d.variant()
	})
	return dict
}

// items calls one for each item of an array, whose items begin at multiples of align.
func (d *decoder) items(align int, one func()) {
	length := int(d.uint32())
	d.align(align)
	end := d.at + length
	for count := 0; d.err == nil && d.at < end; count++ {
		d.elements++
		if count == maxItems || d.elements > maxElements {
			d.err = errMalformed
			return
		}
		one()
	}
	if d.at != end {
		d.err = errMalformed
	}
}

// variant reads a value that says its type itself, or passes over it and returns nil when that
// is not known here. Of a struct, all parts have to be known. Dictionaries are not followed into
// each other, however deep they stand.
func (d *decoder) variant() any {
	signature := d.signature()
	if isPlain(signature) {
		return d.value(signature)
	}
	parts := structParts(signature)
	if parts == nil {
		d.skip(signature, 1)
		return nil
	}
	d.align(8)
	var fields []any
	for _, part := range parts {
		fields = append(fields, d.value(part))
	}
	return fields
}

// structParts returns the types in a struct, or nil when it is none or has one that is not known.
func structParts(signature string) []string {
	if typeEnd(signature) != len(signature) || !strings.HasPrefix(signature, "(") {
		return nil
	}
	var parts []string
	for rest := signature[1 : len(signature)-1]; rest != ""; {
		end := typeEnd(rest)
		if !isPlain(rest[:end]) {
			return nil
		}
		parts = append(parts, rest[:end])
		rest = rest[end:]
	}
	return parts
}

func validString(s string) bool { return utf8.ValidString(s) && strings.IndexByte(s, 0) < 0 }

// Valid reports whether p has the form of an object path.
func (p ObjectPath) Valid() bool {
	if p == "/" {
		return true
	}
	if !strings.HasPrefix(string(p), "/") {
		return false
	}
	for part := range strings.SplitSeq(string(p[1:]), "/") {
		if part == "" || strings.IndexFunc(part, func(r rune) bool {
			return r != '_' && (r < '0' || r > '9') && (r < 'A' || r > 'Z') && (r < 'a' || r > 'z')
		}) >= 0 {
			return false
		}
	}
	return true
}
