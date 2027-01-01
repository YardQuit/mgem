// SPDX-License-Identifier: GPL-3.0-or-later

package relay

import "testing"

func TestLines(t *testing.T) {
	for line, want := range map[string][2]string{
		Line(Item, "  ~/a  b"): {Item, "  ~/a  b"}, Line(Ask, ""): {Ask, ""},
		Line(Say, "a\n"+Mark+Done): {Say, "a " + Mark + Done},
	} {
		if word, text, marked := Parse(line); !marked || word != want[0] || text != want[1] {
			t.Errorf("%q is read as %q with %q", line, word, text)
		}
	}
	for _, line := range []string{"", "x", " " + Line(Done, ""), "MGEM-PROMPT"} {
		if _, _, marked := Parse(line); marked {
			t.Errorf("%q has no mark", line)
		}
	}
}
