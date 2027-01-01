// SPDX-License-Identifier: GPL-3.0-or-later

package main

import "slices"

// What the person can have for a program.
const (
	yes = "yes"
	no  = "no"
	// ask has the program ask again. Where the store has no word for that, what it has is taken away.
	ask = "ask"
)

// kind is something that a program may or may not do, and how the portal keeps that.
type kind struct {
	name string
	// table and entry say where it is. Without an entry, each that the table has is a leave of its own,
	// given to one program.
	table, entry string
	choices      []string
	// read returns which of the choices some words stand for, or nothing where they say nothing. The
	// portal then asks as if there were none.
	read func(words []string) string
	// write returns the words for a choice, or nothing where what there is, old, is to go.
	write func(choice string, old []string) []string
}

// plain is how most are kept: as the choice itself.
func plain(words []string) string {
	if len(words) == 1 && slices.Contains([]string{yes, no, ask}, words[0]) {
		return words[0]
	}
	return ""
}

func plainly(choice string, _ []string) []string { return []string{choice} }

// nowhere is how exact a place a program is told that may not know it, and exact how the portal writes the most.
const (
	nowhere = "NONE"
	exact   = "EXACT"
)

// place reads how exactly a program may know where the computer is, which comes with the time when it last asked.
func place(words []string) string {
	switch {
	case len(words) < 2:
		return ""
	case words[0] == nowhere:
		return no
	}
	return yes
}

func placed(choice string, old []string) []string {
	switch {
	case choice == ask:
		return nil
	case choice == no:
		return []string{nowhere, "0"}
	case place(old) == yes:
		return old
	}
	return []string{exact, "0"}
}

// refused shows what is kept of notices only where they are refused. All others may send them, and the
// Notices window has what becomes of those.
func refused(words []string) string {
	if plain(words) == no {
		return no
	}
	return ""
}

// again is a screen that was shared, with leave to share it once more without a question.
func again([]string) string { return yes }

func never(string, []string) []string { return nil }

var (
	all   = []string{yes, no, ask}
	kinds = []kind{
		{"screenshot", "screenshot", "screenshot", all, plain, plainly},
		{"sharing", "screencast", "", []string{yes, ask}, again, never},
		{"control", "remote-desktop", "", []string{yes, ask}, again, never},
		{"camera", "devices", "camera", all, plain, plainly},
		{"location", "location", "location", all, place, placed},
		{"background", "background", "background", all, plain, plainly},
		{"wallpaper", "wallpaper", "wallpaper", all, plain, plainly},
		{"notices", "notifications", "notification", []string{yes, no}, refused, plainly},
	}
)
