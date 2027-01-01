// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"cmp"
	"errors"
	"slices"
	"strings"

	"mgem/helpers/internal/dbus"
	"mgem/helpers/internal/portal"
	"mgem/helpers/internal/shown"
)

// question is what the window is given. The portal writes most of the words, but the name of the program
// in them is its own, and so can the reason be that it gives.
type question struct {
	// Asker is the ID of the program, or empty for one that has none.
	Asker string `json:"asker"`
	// Title, Subtitle and Body are a paragraph each, and the last two can be empty.
	Title    string `json:"title"`
	Subtitle string `json:"subtitle"`
	Body     string `json:"body"`
	Deny     string `json:"deny"`
	Allow    string `json:"allow"`
	// Over is whether it is to lie on the window of the program.
	Over    bool     `json:"over"`
	Choices []choice `json:"choices"`
}

// choice is something more to choose: one of some options, of which Chosen is the one to begin with. A
// choice without options is a yes or no, with 1 for yes.
type choice struct {
	Label   string   `json:"label"`
	Options []string `json:"options"`
	Chosen  int      `json:"chosen"`

	// id and ids are what the portal knows it and its options by.
	id  string
	ids []string
}

// How much of a question is shown. The portal lets a program give a reason of 256 letters.
const (
	longestText  = 400
	longestName  = 30
	mostChoices  = 8
	mostOptions  = 12
	longestLabel = 80
)

var (
	errChoices = errors.New("the choices cannot be shown")
	// The portal lets no such ID in, and the person could not be told whose the question is.
	errID = errors.New("the ID of the program cannot be shown")
)

// paragraph returns a text as one, so that what a program has written cannot look like more of them.
func paragraph(text string, letters int) string {
	return strings.Join(strings.Fields(shown.Text(text, letters, 1)), " ")
}

// read returns the question that a call asks.
func read(m *dbus.Message) (question, error) {
	text := func(at int) string { return paragraph(m.Body[at].(string), longestText) }
	values, err := m.Plain()
	if err != nil {
		return question{}, err
	}
	options := values[6].(map[string]any)
	word := func(name, usual string) string {
		given, _ := options[name].(string)
		return cmp.Or(paragraph(given, longestName), usual)
	}
	modal, given := options["modal"].(bool)
	q := question{
		Title: text(3), Subtitle: text(4), Body: text(5),
		Deny: word("deny_label", "Deny"), Allow: word("grant_label", "Allow"),
		Over:    m.Body[2] != "" && (modal || !given),
		Choices: []choice{},
	}
	if q.Asker = m.Body[1].(string); q.Asker != "" && portal.Called(q.Asker) != q.Asker {
		return question{}, errID
	}
	list, _ := options["choices"].([]any)
	if options["choices"] != nil && list == nil || len(list) > mostChoices {
		return question{}, errChoices
	}
	for _, one := range list {
		c, err := readChoice(one)
		if err != nil {
			return question{}, err
		}
		q.Choices = append(q.Choices, c)
	}
	return q, nil
}

// readChoice reads one of the type (ssa(ss)s): its ID and label, the same of its options, and the ID of
// the one to begin with.
func readChoice(value any) (choice, error) {
	parts, ok := value.([]any)
	if !ok || len(parts) != 4 {
		return choice{}, errChoices
	}
	id, isText := parts[0].(string)
	label, isLabel := parts[1].(string)
	options, isList := parts[2].([]any)
	first, isFirst := parts[3].(string)
	if !isText || !isLabel || !isList || !isFirst || len(options) > mostOptions {
		return choice{}, errChoices
	}
	c := choice{id: id, Label: paragraph(label, longestLabel), Options: []string{}}
	if len(options) == 0 {
		c.ids = []string{"false", "true"}
	}
	for _, one := range options {
		pair, _ := one.([]any)
		if len(pair) != 2 {
			return choice{}, errChoices
		}
		id, isText := pair[0].(string)
		label, isLabel := pair[1].(string)
		if !isText || !isLabel {
			return choice{}, errChoices
		}
		c.ids = append(c.ids, id)
		c.Options = append(c.Options, paragraph(label, longestName))
	}
	c.Chosen = max(0, slices.Index(c.ids, first))
	return c, nil
}

// result is what the portal is told beside the answer that it is allowed: for each choice the place of
// the option that was chosen.
func (q question) result(chosen []int) (dbus.Dict, error) {
	if len(chosen) != len(q.Choices) {
		return nil, errors.New("the window has not said what was chosen")
	}
	if len(chosen) == 0 {
		return dbus.Dict{}, nil
	}
	var pairs []any
	for i, c := range q.Choices {
		if chosen[i] < 0 || chosen[i] >= len(c.ids) {
			return nil, errors.New("the window has chosen what there is not")
		}
		pairs = append(pairs, []any{c.id, c.ids[chosen[i]]})
	}
	body, err := dbus.Arguments("a(ss)", []any{pairs})
	if err != nil {
		return nil, err
	}
	return dbus.Dict{"choices": body[0]}, nil
}
