// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"bufio"
	"cmp"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"sync"
)

// kinds knows which types of files are also others, as a script is a text, by the system's database of types.
type kinds struct {
	// real has the usual name of each alias, and under the types that are a kind of each one.
	real  map[string]string
	under map[string][]string
}

// known is read once, when a program first asks for a type. A type that is added later is missed until this
// program is started again, which is at the latest in the next session.
var known = sync.OnceValue(func() kinds {
	var folders []string
	for folder := range strings.SplitSeq(cmp.Or(os.Getenv("XDG_DATA_DIRS"), "/usr/local/share:/usr/share"), ":") {
		folders = append(folders, filepath.Join(folder, "mime"))
	}
	data := os.Getenv("XDG_DATA_HOME")
	if home, err := os.UserHomeDir(); data == "" && err == nil {
		data = filepath.Join(home, ".local", "share")
	}
	return readKinds(append(folders, filepath.Join(data, "mime")))
})

func readKinds(folders []string) kinds {
	k := kinds{map[string]string{}, map[string][]string{}}
	pairs := func(name string, each func(one, other string)) {
		for _, folder := range folders {
			file, err := os.Open(filepath.Join(folder, name))
			if err != nil {
				continue
			}
			for lines := bufio.NewScanner(file); lines.Scan(); {
				if one, other, ok := strings.Cut(lines.Text(), " "); ok {
					each(one, other)
				}
			}
			file.Close()
		}
	}
	pairs("aliases", func(alias, real string) { k.real[alias] = real })
	pairs("subclasses", func(kind, parent string) { k.under[parent] = append(k.under[parent], kind) })
	return k
}

// of returns the types that files of the type wanted can have, also those with "*" for all of a family.
func (k kinds) of(wanted string) []string {
	wanted = strings.ToLower(wanted)
	wanted = cmp.Or(k.real[wanted], wanted)
	if wanted == "application/octet-stream" || wanted == "*" {
		return []string{"*/*"}
	}
	all := []string{wanted}
	if wanted == "text/plain" {
		all = append(all, "text/*")
	}
	for i := 0; i < len(all); i++ {
		for _, one := range k.under[all[i]] {
			if !slices.Contains(all, one) {
				all = append(all, one)
			}
		}
	}
	return all
}
