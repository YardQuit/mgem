// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"encoding/json"
	"math"
	"os"
	"path/filepath"
)

// settings are those of the prompt among MGEM's. Their names and limits are also in qml/Mgem/Settings/Look.js.
type settings struct {
	on, sudo, remote, container, git, counts, took bool
	folders, lines                                 int
}

// defaults returns the settings of a file that says nothing.
func defaults() settings {
	return settings{on: true, sudo: true, remote: true, container: true, git: true, counts: true, took: true,
		folders: 3, lines: 2}
}

// parseSettings takes what a settings file says. What is not known, is of another kind or is in a file that is no
// JSON object counts for nothing.
func parseSettings(text []byte) settings {
	s := defaults()
	var found map[string]any
	if json.Unmarshal(text, &found) != nil {
		return s
	}
	for name, value := range s.flags() {
		if given, ok := found[name].(bool); ok {
			*value = given
		}
	}
	number := func(name string, from, to int, value *int) {
		if given, ok := found[name].(float64); ok {
			*value = int(math.Floor(min(max(given, float64(from)), float64(to)) + 0.5))
		}
	}
	number("promptFolders", 1, 5, &s.folders)
	number("promptLines", 1, 2, &s.lines)
	return s
}

// flags are the settings that are on or off, by their names in the file.
func (s *settings) flags() map[string]*bool {
	return map[string]*bool{
		"prompt": &s.on, "promptSudo": &s.sudo, "promptRemote": &s.remote, "promptContainer": &s.container,
		"promptGit": &s.git, "promptCounts": &s.counts, "promptTime": &s.took,
	}
}

// forAnother returns the settings as a file for another computer. That the prompt is switched off is left out: nobody
// puts it there to see nothing.
func (s settings) forAnother() []byte {
	all := map[string]any{"promptFolders": s.folders, "promptLines": s.lines}
	for name, value := range s.flags() {
		all[name] = *value
	}
	delete(all, "prompt")
	text, _ := json.MarshalIndent(all, "", "  ")
	return append(text, '\n')
}

// aloneSettings is the file below the home folder that has the settings on a computer without MGEM. It is not MGEM's
// own, so neither is ever written over the other.
const aloneSettings = ".config/mgem/prompt.json"

// fullSettings returns where MGEM's settings file is.
func fullSettings() string {
	folder := os.Getenv("XDG_CONFIG_HOME")
	if folder == "" {
		folder = filepath.Join(os.Getenv("HOME"), ".config")
	}
	return filepath.Join(folder, "mgem", "settings.json")
}

// forEveryAccount is whether the package has set up the prompt on this computer, or on the one that has this container.
func forEveryAccount() bool {
	for _, place := range []string{"", "/run/host"} {
		if _, err := os.Stat(place + packageFile); err == nil {
			return true
		}
	}
	return false
}

// loadSettings reads MGEM's settings file. A Distrobox with a home of its own that has none goes by the one of the
// computer, and where the prompt is installed for one account alone its file there counts.
func loadSettings() settings {
	places := []string{fullSettings()}
	if host := os.Getenv("DISTROBOX_HOST_HOME"); host != "" {
		places = append(places, filepath.Join(host, ".config", "mgem", "settings.json"))
	}
	for _, place := range places {
		if text, ok := settingsAt(place); ok {
			return parseSettings(text)
		}
	}
	if !forEveryAccount() {
		if text, ok := settingsAt(filepath.Join(os.Getenv("HOME"), aloneSettings)); ok {
			return parseSettings(text)
		}
	}
	return defaults()
}

// settingsAt returns what the settings file at this path says, if there is one that can be read.
func settingsAt(path string) ([]byte, bool) {
	if !filepath.IsAbs(path) {
		return nil, false
	}
	text, err := readSmall(path, maxInput)
	return text, err == nil
}
