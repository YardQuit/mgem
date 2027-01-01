// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"context"

	"mgem/helpers/internal/portal"
	"mgem/helpers/internal/shown"
)

// question is what the window is given: who asks, and what there is to choose from. The lists stay as they are while
// it is open, so that nothing moves under the pointer.
type question struct {
	// Asker is the ID of the program, or the name of its file where it has none, with Named false.
	Asker string `json:"asker"`
	Named bool   `json:"named"`
	// Class is that of the windows of the program, over which it opens, or empty.
	Class string `json:"class"`
	// WantsScreens and WantsWindows are what the program has asked for. A part of a screen is always offered.
	WantsScreens bool `json:"wantsScreens"`
	WantsWindows bool `json:"wantsWindows"`
	// Again is whether it can be offered to share a whole screen the next time without a question.
	Again   bool         `json:"again"`
	Screens []screenLine `json:"screens"`
	Windows []windowLine `json:"windows"`
}

// screenLine and windowLine are what is shown of one.
type screenLine struct {
	Name  string `json:"name"`
	Label string `json:"label"`
}

type windowLine struct {
	Address string `json:"address"`
	Title   string `json:"title"`
	Class   string `json:"class"`
}

// answer is what the window says at its end: "share" with a choice, or "cancel". Anything else, or nothing, is no
// answer.
type answer struct {
	Answer string `json:"answer"`
	Again  bool   `json:"again"`
	choice
}

// question returns the one for a session of a program.
func (f facts) question(asker string, named bool, s *session) question {
	q := question{Asker: asker, Named: named, Class: s.id, WantsScreens: s.wants.types&screens != 0,
		WantsWindows: s.wants.types&windows != 0, Again: s.id != "" && s.wants.persist == lasting,
		Screens: []screenLine{}, Windows: []windowLine{}}
	for _, one := range f.screens {
		if !one.Disabled {
			q.Screens = append(q.Screens, screenLine{one.Name, f.called(one)})
		}
	}
	for _, one := range f.windows {
		if q.WantsWindows && one.Mapped && one.StableID != "" && !refuses(one.Address) {
			q.Windows = append(q.Windows, windowLine{one.Address, shown.Text(one.Title, most, 1), shown.Text(one.Class, 80, 1)})
		}
	}
	return q
}

// page shows a question. A test has its own.
var page = portal.NewWindow("share.qml")

// show puts a question to the person and waits for the answer.
func show(ctx context.Context, q question) (answer, error) {
	var given answer
	err := page.Ask(ctx, q, &given)
	return given, err
}
