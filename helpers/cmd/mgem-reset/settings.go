// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"bytes"
	"encoding/json"
	"errors"
	"io"
	"os"
	"slices"
	"syscall"
)

// A settings file larger than this is none that MGEM has written.
const maxFile = 4 << 20

var errUnread = errors.New("this is no file with settings")

// readFile reads a file of the person's, also through a link. It never waits for one that is a
// pipe, and takes no more than maxFile.
func readFile(path string) ([]byte, error) {
	file, err := os.OpenFile(path, os.O_RDONLY|syscall.O_NONBLOCK, 0)
	if err != nil {
		return nil, err
	}
	defer file.Close()
	if facts, err := file.Stat(); err != nil || !facts.Mode().IsRegular() {
		return nil, errUnread
	}
	data, err := io.ReadAll(io.LimitReader(file, maxFile+1))
	if err == nil && len(data) > maxFile {
		err = errUnread
	}
	return data, err
}

// without returns the text of a settings file less the settings with these names, and how many
// of them it had. All else stays as it was written, in its order, also what MGEM does not know.
func without(path string, names []string) ([]byte, int, error) {
	data, err := readFile(path)
	if err != nil {
		return nil, 0, err
	}
	// The program that has made the file empty meant no settings.
	if len(bytes.TrimSpace(data)) == 0 {
		return []byte("{}\n"), 0, nil
	}
	// The whole is looked at first: a decoder would not see what comes after the end.
	if !json.Valid(data) {
		return nil, 0, errUnread
	}
	in := json.NewDecoder(bytes.NewReader(data))
	if start, err := in.Token(); err != nil || start != json.Delim('{') {
		return nil, 0, errUnread
	}
	out, gone := bytes.NewBufferString("{"), 0
	for in.More() {
		key, err := in.Token()
		var value json.RawMessage
		if err == nil {
			err = in.Decode(&value)
		}
		if err != nil {
			return nil, 0, errUnread
		}
		if slices.Contains(names, key.(string)) {
			gone++
			continue
		}
		name, err := json.Marshal(key)
		if err != nil {
			return nil, 0, err
		}
		if out.Len() > 1 {
			out.WriteByte(',')
		}
		out.Write(name)
		out.WriteByte(':')
		out.Write(value)
	}
	out.WriteByte('}')
	var text bytes.Buffer
	if err := json.Indent(&text, out.Bytes(), "", "    "); err != nil {
		return nil, 0, err
	}
	text.WriteByte('\n')
	return text.Bytes(), gone, nil
}
