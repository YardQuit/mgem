// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"crypto/sha256"
	"errors"
	"fmt"
	"io/fs"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"syscall"

	"mgem/helpers/internal/whole"
)

// record is what "install" has put into a home folder, so that "remove" takes that and nothing else. It is a file of
// lines: "file", a SHA-256 sum and a path, or "made" and the path of a folder, or of the ~/.bashrc, that was not there
// before. It is written before the files that it names, so a path can have two sums: that of the file that is there and
// that of the one that is to take its place.
type record struct {
	files map[string][]string
	made  []string
	// kept is whether there is such a file.
	kept bool
}

// readRecord returns the record of a home folder, which is empty where nothing was installed.
func readRecord(home string) *record {
	r := &record{files: map[string][]string{}}
	text, err := whole.Read(filepath.Join(home, recordPath), 1<<16)
	if err != nil {
		return r
	}
	r.kept = true
	for line := range strings.Lines(string(text)) {
		kind, rest, _ := strings.Cut(strings.TrimSuffix(line, "\n"), " ")
		switch kind {
		case "file":
			sum, path, _ := strings.Cut(rest, " ")
			r.files[path] = append(r.files[path], sum)
		case "made":
			r.made = append(r.made, rest)
		}
	}
	return r
}

// text returns what the file says.
func (r *record) text() []byte {
	var found strings.Builder
	for _, path := range installed {
		for _, sum := range r.files[path] {
			fmt.Fprintln(&found, "file", sum, path)
		}
	}
	for _, path := range r.made {
		fmt.Fprintln(&found, "made", path)
	}
	return []byte(found.String())
}

// sumOf returns the SHA-256 sum of something as the record and sha256sum write it.
func sumOf(data []byte) string { return fmt.Sprintf("%x", sha256.Sum256(data)) }

// The biggest file that is looked at to see whose it is.
const maxPiece = 64 << 20

// find returns the sum of the file at a path of the home folder, and whether the record has it. Anything there that
// is no ordinary file has no sum and is not in the record. Nothing there gives there as false.
func (r *record) find(home, path string) (sum string, ours, there bool) {
	full := filepath.Join(home, path)
	if _, err := os.Lstat(full); errors.Is(err, fs.ErrNotExist) || errors.Is(err, syscall.ENOTDIR) {
		return "", false, false
	}
	data, err := whole.Read(full, maxPiece)
	if err != nil {
		return "", false, true
	}
	sum = sumOf(data)
	return sum, slices.Contains(r.files[path], sum), true
}
