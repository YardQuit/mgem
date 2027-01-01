// SPDX-License-Identifier: GPL-3.0-or-later

package desktop

import (
	"maps"
	"strings"
	"testing"
	"time"
)

// The lines of a file are those that systemd reads.
func TestLinesAsSystemdReadsThem(t *testing.T) {
	const head = "[Desktop Entry]\n"
	for text, want := range map[string]map[string]string{
		head + "A=1\rB=2\x00C=3\r\nD=4\n\rE=5": {"A": "1", "B": "2", "C": "3", "D": "4", "E": "5"},
		head + "A=1 \\\nB=2\nC=3\n":            {"A": "1  B=2", "C": "3"},
		head + "A=1\\\\\nB=2\n":                {"A": `1\\`, "B": "2"},
		head + "A=1 \\\n# c\n; d\n2\nB=3\n":    {"A": "1  2", "B": "3"},
		head + "# c \\\nA=1\n":                 {"A": "1"},
		head + "A=1 \\\x00\nB=2\n":             {"A": "1", "B": "2"},
		head + "A=1 \\\n":                      {"A": "1"},
		head + "\u00a0A=1\nB=2\u00a0\n":        {"\u00a0A": "1", "B": "2\u00a0"},
		"\ufeff" + head + "A=1\n":              {"A": "1"},
		"\u00a0[Desktop Entry]\nA=1\n":         {},
		head + "A=1\n[Other]\nB=2\n":           {"A": "1"},
		head + "\t A = 1 \t\n":                 {"A": "1"},
		head + ";A=1\n  # B=2\n":               {},
		head + "A=1\n\n\nB=2\x00\x00C=3\x00\n": {"A": "1", "B": "2", "C": "3"},
	} {
		if got := Parse(text).Keys; !maps.Equal(got, want) {
			t.Errorf("%q: %q, not %q", text, got, want)
		}
		var whole strings.Builder
		Parse(text).Lines(func(line, _ string) string {
			whole.WriteString(line)
			return line
		})
		if whole.String() != text {
			t.Errorf("%q is parted as %q", text, whole.String())
		}
	}
}

// A line that goes on through the largest file there is takes no longer to read than others.
func TestALongContinuedLine(t *testing.T) {
	for _, step := range []string{"\\\n", "\\\n# c\n"} {
		text := "[Desktop Entry]\nComment=" + strings.Repeat(step, Largest/len(step)) + "x\nA=1\n"
		begun := time.Now()
		e := Parse(text)
		if took := time.Since(begun); took > time.Second {
			t.Errorf("%q: read in %v", step, took)
		}
		if e.Keys["A"] != "1" {
			t.Errorf("%q: %q", step, e.Keys["A"])
		}
	}
}

// Switching off and on gives a file back to the byte, whatever ends its lines.
func TestOffAndOnKeepTheBytes(t *testing.T) {
	for _, text := range []string{
		"[Desktop Entry]\r\n\r\nType=Application\r\n",
		"[Desktop Entry]\r\nType=Application\r\n\r\n",
		"[Desktop Entry]\n\rType=Application\n\r",
		"[Desktop Entry]\r\rType=Application\r",
		"[Desktop Entry]\x00\x00Type=Application\x00",
		"[Desktop Entry]\n\nType=Application\n",
	} {
		off, err := Parse(text).SwitchedOff()
		if err != nil {
			t.Fatal(err)
		}
		if back := Parse(off).Without("Hidden"); back != text {
			t.Errorf("%q: off %q, on %q", text, off, back)
		}
	}
}

// A line that is written anew, or added, ends as the one whose place it takes or follows.
func TestWrittenLinesEndAsTheOthers(t *testing.T) {
	const text = "[Desktop Entry]\r\nA=1\r\n\r\n"
	got := Parse(text).With(map[string]string{"A": "2", "B": "3"})
	if want := "[Desktop Entry]\r\nB=3\r\nA=2\r\n\r\n"; got != want {
		t.Errorf("%q, not %q", got, want)
	}
	off, err := Parse("[Desktop Entry]\r\nHidden=false\r\n\r\n").SwitchedOff()
	if want := "[Desktop Entry]\r\nHidden=true\r\n\r\n"; err != nil || off != want {
		t.Errorf("%q, %v, not %q", off, err, want)
	}
}

func TestWith(t *testing.T) {
	for _, one := range []struct {
		text   string
		values map[string]string
		want   string
	}{
		// A key that stands twice is left once.
		{"[Desktop Entry]\nA=1\nB=2\nA=3\n", map[string]string{"A": "9"}, "[Desktop Entry]\nA=9\nB=2\n"},
		// The name of the group can be the last line, without a line break.
		{"[Desktop Entry]", map[string]string{"A": "9"}, "[Desktop Entry]\nA=9\n"},
		// New keys are added once, also where the group stands twice.
		{"[Desktop Entry]\n[X]\n[Desktop Entry]\n", map[string]string{"A": "9"},
			"[Desktop Entry]\nA=9\n[X]\n[Desktop Entry]\n"},
		// Lines that go on are changed as a whole.
		{"[Desktop Entry]\nA=1 \\\n2\nB=3\n", map[string]string{"A": "9"}, "[Desktop Entry]\nA=9\nB=3\n"},
	} {
		if got := Parse(one.text).With(one.values); got != one.want {
			t.Errorf("%q with %q: %q, not %q", one.text, one.values, got, one.want)
		}
	}
}

func TestLocalizedWithoutALanguage(t *testing.T) {
	e := Parse("[Desktop Entry]\nName=a\nName[]=b\n")
	if got := e.Localized("Name", ""); got != "Name" {
		t.Errorf("%q", got)
	}
}
