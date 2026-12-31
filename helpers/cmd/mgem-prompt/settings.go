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
	for name, value := range map[string]*bool{
		"prompt": &s.on, "promptSudo": &s.sudo, "promptRemote": &s.remote, "promptContainer": &s.container,
		"promptGit": &s.git, "promptCounts": &s.counts, "promptTime": &s.took,
	} {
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

// loadSettings reads MGEM's settings file. A Distrobox with a home of its own that has none goes by the one of the
// computer.
func loadSettings() settings {
	places := []string{os.Getenv("XDG_CONFIG_HOME")}
	if places[0] == "" {
		places[0] = filepath.Join(os.Getenv("HOME"), ".config")
	}
	if host := os.Getenv("DISTROBOX_HOST_HOME"); host != "" {
		places = append(places, filepath.Join(host, ".config"))
	}
	for _, place := range places {
		if !filepath.IsAbs(place) {
			continue
		}
		if text, err := readSmall(filepath.Join(place, "mgem", "settings.json"), maxInput); err == nil {
			return parseSettings(text)
		}
	}
	return defaults()
}
