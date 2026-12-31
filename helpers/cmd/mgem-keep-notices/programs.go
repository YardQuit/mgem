// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"fmt"
	"os"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"

	"mgem/helpers/internal/shown"
)

// identity is what is known of a program that sends notices, other than what it says itself.
type identity struct {
	// found is whether the program was still there to be looked at. The rest is empty if not.
	found bool
	// app is the id of the Flatpak app that it runs in, or empty.
	app string
	// file is the name of the program that runs.
	file string
}

var (
	flatpak = regexp.MustCompile(`/app-flatpak-(\S+)-\d+\.scope`)
	escaped = regexp.MustCompile(`\\x[0-9a-f]{2}`)
)

// identify returns what a process is, by what the kernel says of it below proc, which is /proc.
func identify(proc string, process uint32) identity {
	folder := filepath.Join(proc, fmt.Sprint(process))
	var found identity
	if groups, err := os.ReadFile(filepath.Join(folder, "cgroup")); err == nil {
		found.found = true
		if scope := flatpak.FindSubmatch(groups); scope != nil {
			// As systemd writes what cannot stand in the name of a unit.
			name := escaped.ReplaceAllStringFunc(string(scope[1]), func(code string) string {
				value, _ := strconv.ParseUint(code[2:], 16, 8)
				return string([]byte{byte(value)})
			})
			found.app = shown.Text(name, maxApp, 1)
		}
	}
	if path, err := os.Readlink(filepath.Join(folder, "exe")); err == nil {
		found.file = shown.Text(filepath.Base(strings.TrimSuffix(path, " (deleted)")), maxName, 1)
	}
	return found
}
