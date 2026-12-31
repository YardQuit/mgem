// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"bytes"
	"maps"
	"os"
	"path"
	"slices"
	"strconv"
	"strings"
)

// The places drives are mounted, and whether they are in use. A mount point holds an empty
// file .no_mount. While that file can be seen, nothing is mounted there.

// markers are the names of that file. The second is an older one that still counts.
var markers = []string{".no_mount", "no_mount"}

// maxLinks is how many links are followed in one path before it is taken for a circle.
const maxLinks = 40

// mountPoint is a place a drive is mounted or meant to be.
type mountPoint struct {
	// InFstab is set where it has a line in /etc/fstab.
	InFstab bool `json:"in_fstab"`
	// Marker is set where the marker file is there. It is not looked for while a drive is
	// mounted over it.
	Marker bool `json:"marker"`
	// Path is the folder, as written in /etc/fstab if it is there.
	Path  string `json:"path"`
	State state  `json:"state"`
}

// state says whether a drive is at its mount point.
type state string

const (
	mounted state = "mounted"
	// unused is where nothing is mounted, and nothing is expected at boot.
	unused state = "unused"
	// missing is where /etc/fstab says a drive belongs, and it is not there.
	missing state = "missing"
)

// readMountPoints lists the mount points of this computer.
func readMountPoints() []mountPoint {
	// Without one of the files there is simply nothing that it would have named.
	fstab, _ := os.ReadFile("/etc/fstab")
	mountinfo, _ := os.ReadFile("/proc/self/mountinfo")
	return mountPoints(fstab, mountinfo, "/mnt")
}

// mountPoints lists the mount points named in fstab, and those with a marker or a drive
// directly below folder. Folders with something mounted on them are not opened: a network drive
// that has gone away would hold the program.
func mountPoints(fstab, mountinfo []byte, folder string) []mountPoint {
	mountedAt := map[string]bool{}
	for _, line := range lines(mountinfo) {
		if at, ok := field(line, 4); ok {
			mountedAt[normal(at)] = true
		}
	}
	// The mount points found, by where they are once the links are followed.
	found := map[string]mountPoint{}
	look := func(place string, point mountPoint) mountPoint {
		if mountedAt[place] {
			point.State = mounted
		} else {
			point.Marker = hasMarker(place)
		}
		return point
	}
	for _, line := range lines(fstab) {
		at, ok := field(line, 1)
		if bytes.HasPrefix(line, []byte("#")) || !ok || !path.IsAbs(at) || isSystem(at) {
			continue
		}
		place := resolve(at, mountedAt)
		found[place] = look(place, mountPoint{Path: at, State: missing, InFstab: true})
	}
	below := resolve(folder, mountedAt)
	// What could be read of the folder counts, also where not all of it could.
	entries, _ := os.ReadDir(below)
	for _, entry := range entries {
		place := join(below, entry.Name())
		if _, ok := found[place]; ok {
			continue
		}
		if point := look(place, mountPoint{Path: place, State: unused}); point.State == mounted || point.Marker {
			found[place] = point
		}
	}
	points := []mountPoint{}
	for _, place := range slices.SortedFunc(maps.Keys(found), comparePaths) {
		points = append(points, found[place])
	}
	return points
}

// isSystem reports whether a mount point is a part of the running system itself, not a place
// for drives a person adds.
func isSystem(at string) bool {
	switch at {
	case "/", "/boot", "/boot/efi", "/efi", "/etc", "/sysroot", "/usr", "/var":
		return true
	}
	return false
}

func hasMarker(folder string) bool {
	return slices.ContainsFunc(markers, func(name string) bool {
		info, err := os.Lstat(join(folder, name))
		return err == nil && info.Mode().IsRegular()
	})
}

// parts returns the names in a path, without the empty ones and the dots that change nothing.
func parts(at string) []string {
	return slices.DeleteFunc(strings.Split(at, "/"), func(name string) bool { return name == "" || name == "." })
}

// normal returns an absolute path with one stroke between its names and none at the end. Unlike
// path.Clean it leaves "..", which after a link does not mean what it seems to.
func normal(at string) string { return "/" + strings.Join(parts(at), "/") }

func join(folder, name string) string { return strings.TrimSuffix(folder, "/") + "/" + name }

// comparePaths orders paths name by name, so that what is in a folder comes right after it.
func comparePaths(a, b string) int { return slices.Compare(parts(a), parts(b)) }

// resolve follows the links in an absolute path, without touching anything that is mounted.
func resolve(at string, mountedAt map[string]bool) string {
	done, rest, links := "/", parts(at), 0
	for len(rest) > 0 {
		name := rest[0]
		rest = rest[1:]
		if name == ".." {
			done = path.Dir(done)
			continue
		}
		next := join(done, name)
		if !mountedAt[next] && links < maxLinks {
			if target, err := os.Readlink(next); err == nil {
				links++
				if path.IsAbs(target) {
					done = "/"
				}
				rest = append(parts(target), rest...)
				continue
			}
		}
		done = next
	}
	return done
}

// lines returns the lines of a text that hold more than space, without the space around them.
func lines(text []byte) [][]byte {
	var found [][]byte
	for line := range bytes.SplitSeq(text, []byte("\n")) {
		if line = bytes.TrimFunc(line, isSpace); len(line) > 0 {
			found = append(found, line)
		}
	}
	return found
}

// isSpace reports whether a character separates the fields of fstab and mountinfo.
func isSpace(r rune) bool { return strings.ContainsRune(" \t\n\f\r", r) }

// field returns a field of a line, counted from 0, with codes such as \040 for a space turned
// back.
func field(line []byte, number int) (string, bool) {
	// Not bytes.FieldsFunc, which would take what is not UTF-8 for one character each.
	var raw []byte
	for i, count := 0, 0; i < len(line); count++ {
		for i < len(line) && isSpace(rune(line[i])) {
			i++
		}
		start := i
		for i < len(line) && !isSpace(rune(line[i])) {
			i++
		}
		if count == number {
			raw = line[start:i]
			break
		}
	}
	if len(raw) == 0 {
		return "", false
	}
	var text []byte
	for at := 0; at < len(raw); at++ {
		if raw[at] == '\\' && at+4 <= len(raw) {
			if code, err := strconv.ParseUint(string(raw[at+1:at+4]), 8, 8); err == nil {
				text = append(text, byte(code))
				at += 3
				continue
			}
		}
		text = append(text, raw[at])
	}
	return string(text), true
}
