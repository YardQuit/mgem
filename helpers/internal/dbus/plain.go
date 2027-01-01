// SPDX-License-Identifier: GPL-3.0-or-later

package dbus

import (
	"encoding/binary"
	"encoding/json"
	"errors"
	"fmt"
	"maps"
	"math"
	"slices"
	"strconv"
)

// argument is a value for the bus as encoding/json reads it, with the type that it is to have.
type argument struct {
	kind  string
	value any
}

// Arguments returns what a call with arguments of these types has for its Body, of values as encoding/json reads them
// with UseNumber. A dictionary is an object, whose keys are strings on the bus too, and an array or a struct is a list.
// A variant is a list of two, its type and its value. What Plain returns can be sent on, but for the variants in it.
func Arguments(signature string, values []any) ([]any, error) {
	var body []any
	for rest := signature; rest != ""; {
		end := typeEnd(rest)
		if end == 0 || len(body) == len(values) {
			return nil, fmt.Errorf("the arguments do not go with the signature %q", signature)
		}
		one := argument{rest[:end], values[len(body)]}
		// What cannot be sent is said now, and not in the middle of something.
		if err := new(encoder).plain(one.kind, one.value, 0); err != nil {
			return nil, err
		}
		body = append(body, one)
		rest = rest[end:]
	}
	if len(body) != len(values) {
		return nil, fmt.Errorf("the arguments do not go with the signature %q", signature)
	}
	return body, nil
}

// Plain returns the arguments of a message that was read, whatever their types, as encoding/json can write them: a
// dictionary as a map by the texts of its keys, an array or a struct as a list, and a variant as what is in it.
func (m *Message) Plain() ([]any, error) {
	d := &decoder{data: m.data, order: m.order}
	values := []any{}
	for rest := m.Signature; rest != "" && d.err == nil; {
		end := typeEnd(rest)
		values = append(values, d.plain(rest[:end], 0))
		rest = rest[end:]
	}
	return values, d.err
}

// sizes is how many bits the numbers of each type have.
var sizes = map[byte]int{'y': 8, 'n': 16, 'q': 16, 'i': 32, 'u': 32, 'x': 64, 't': 64}

// plain writes a value as the type that kind is.
func (e *encoder) plain(kind string, v any, depth int) error {
	wrong := fmt.Errorf("a %T cannot be sent as %q", v, kind)
	if kind == "" || typeEnd(kind) != len(kind) || depth > maxDepth {
		return wrong
	}
	switch kind[0] {
	case 's', 'o', 'g':
		text, ok := v.(string)
		if !ok {
			return wrong
		}
		switch kind {
		case "o":
			_, err := e.value(ObjectPath(text))
			return err
		case "g":
			if len(text) > 255 || !validString(text) {
				return wrong
			}
			e.signature(text)
			return nil
		}
		_, err := e.value(text)
		return err
	case 'b':
		if _, ok := v.(bool); !ok {
			return wrong
		}
		_, err := e.value(v)
		return err
	case 'y', 'n', 'q', 'i', 'u', 'x', 't', 'd':
		switch v.(type) {
		case json.Number, byte, int, int16, uint16, int32, uint32, int64, uint64, float64:
			return e.number(kind[0], fmt.Sprint(v))
		}
		return wrong
	case 'v':
		pair, ok := v.([]any)
		if !ok || len(pair) != 2 {
			return wrong
		}
		inside, ok := pair[0].(string)
		if !ok || len(inside) > 255 {
			return wrong
		}
		e.signature(inside)
		return e.plain(inside, pair[1], depth+1)
	case '(':
		list, ok := v.([]any)
		if !ok {
			return wrong
		}
		e.align(8)
		for rest := kind[1 : len(kind)-1]; rest != ""; list = list[1:] {
			end := typeEnd(rest)
			if end == 0 || len(list) == 0 {
				return wrong
			}
			if err := e.plain(rest[:end], list[0], depth+1); err != nil {
				return err
			}
			rest = rest[end:]
		}
		if len(list) != 0 {
			return wrong
		}
		return nil
	case 'a':
		return e.array(kind, v, depth)
	}
	return wrong
}

// array writes a list, or an object as a dictionary.
func (e *encoder) array(kind string, v any, depth int) error {
	e.uint32(0)
	length := e.Len()
	e.align(alignment(kind[1]))
	start := e.Len()
	switch v := v.(type) {
	case []any:
		if kind[1] == '{' {
			return fmt.Errorf("a list cannot be sent as %q", kind)
		}
		for _, one := range v {
			if err := e.plain(kind[1:], one, depth+1); err != nil {
				return err
			}
		}
	case map[string]any:
		if len(kind) < 5 || kind[1] != '{' || kind[2] != 's' && kind[2] != 'o' && kind[2] != 'g' {
			return fmt.Errorf("an object cannot be sent as %q", kind)
		}
		for _, name := range slices.Sorted(maps.Keys(v)) {
			e.align(8)
			if err := e.plain(kind[2:3], name, depth+1); err != nil {
				return err
			}
			if err := e.plain(kind[3:len(kind)-1], v[name], depth+1); err != nil {
				return err
			}
		}
	default:
		return fmt.Errorf("a %T cannot be sent as %q", v, kind)
	}
	// Its length comes first, and is known only now.
	binary.LittleEndian.PutUint32(e.Bytes()[length-4:], uint32(e.Len()-start))
	return nil
}

// number writes a number of this kind.
func (e *encoder) number(kind byte, text string) error {
	var bits uint64
	var err error
	switch kind {
	case 'd':
		var float float64
		float, err = strconv.ParseFloat(text, 64)
		bits = math.Float64bits(float)
	case 'n', 'i', 'x':
		var signed int64
		signed, err = strconv.ParseInt(text, 10, sizes[kind])
		bits = uint64(signed)
	default:
		bits, err = strconv.ParseUint(text, 10, sizes[kind])
	}
	if err != nil {
		return err
	}
	size := 8
	if kind != 'd' {
		size = sizes[kind] / 8
	}
	e.align(size)
	e.Write(binary.LittleEndian.AppendUint64(nil, bits)[:size])
	return nil
}

// plain reads a value of the type that kind is.
func (d *decoder) plain(kind string, depth int) any {
	if kind == "" || typeEnd(kind) != len(kind) || depth > maxDepth {
		d.err = errMalformed
		return nil
	}
	switch kind[0] {
	case 's', 'o', 'u', 't', 'q', 'i', 'b', 'y':
		return d.value(kind)
	case 'g':
		return d.signature()
	case 'n':
		return int16(d.value("q").(uint16))
	case 'x':
		return int64(d.value("t").(uint64))
	case 'd':
		float := math.Float64frombits(d.value("t").(uint64))
		if math.IsNaN(float) || math.IsInf(float, 0) {
			d.err = errors.New("a number from the bus that is none")
		}
		return float
	case 'v':
		return d.plain(d.signature(), depth+1)
	case '(':
		d.align(8)
		list := []any{}
		for rest := kind[1 : len(kind)-1]; rest != "" && d.err == nil; {
			end := typeEnd(rest)
			list = append(list, d.plain(rest[:end], depth+1))
			rest = rest[end:]
		}
		return list
	case 'a':
		if kind[1] != '{' {
			list := []any{}
			d.items(alignment(kind[1]), func() { list = append(list, d.plain(kind[1:], depth+1)) })
			return list
		}
		dict := map[string]any{}
		// The key is of one letter, as only what has no parts can be one.
		if len(kind) < 5 {
			d.err = errMalformed
			return nil
		}
		d.items(8, func() {
			d.align(8)
			name := fmt.Sprint(d.plain(kind[2:3], depth+1))
			dict[name] = d.plain(kind[3:len(kind)-1], depth+1)
		})
		return dict
	}
	d.err = errMalformed
	return nil
}
