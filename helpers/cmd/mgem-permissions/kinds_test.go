// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"slices"
	"testing"
)

func named(name string) kind {
	return kinds[slices.IndexFunc(kinds, func(k kind) bool { return k.name == name })]
}

// What the portal takes for nothing is not shown as an answer.
func TestWhatIsRead(t *testing.T) {
	for _, one := range []struct {
		kind  string
		words []string
		want  string
	}{
		{"camera", []string{"yes"}, yes}, {"camera", []string{"no"}, no}, {"camera", []string{"ask"}, ask},
		{"camera", nil, ""}, {"camera", []string{"yes", "no"}, ""}, {"camera", []string{"YES"}, ""},
		{"location", []string{"EXACT", "12"}, yes}, {"location", []string{"CITY", "0"}, yes},
		{"location", []string{"NONE", "0"}, no}, {"location", []string{"EXACT"}, ""}, {"location", nil, ""},
		{"notices", []string{"no"}, no}, {"notices", []string{"yes"}, ""}, {"notices", []string{"ask"}, ""},
		{"sharing", []string{"yes"}, yes}, {"sharing", nil, yes},
	} {
		if got := named(one.kind).read(one.words); got != one.want {
			t.Errorf("%s %q is %q, not %q", one.kind, one.words, got, one.want)
		}
	}
}

func TestWhatIsWritten(t *testing.T) {
	for _, one := range []struct {
		kind, choice string
		old, want    []string
	}{
		{"camera", ask, []string{"no"}, []string{"ask"}}, {"background", no, nil, []string{"no"}},
		{"location", yes, []string{"CITY", "7"}, []string{"CITY", "7"}},
		{"location", yes, []string{"NONE", "0"}, []string{"EXACT", "0"}}, {"location", yes, nil, []string{"EXACT", "0"}},
		{"location", no, []string{"CITY", "7"}, []string{"NONE", "0"}}, {"location", ask, []string{"CITY", "7"}, nil},
		{"sharing", ask, []string{"yes"}, nil},
	} {
		got := named(one.kind).write(one.choice, one.old)
		if !slices.Equal(got, one.want) || (got == nil) != (one.want == nil) {
			t.Errorf("%s %s after %q is %q, not %q", one.kind, one.choice, one.old, got, one.want)
		}
		if back := named(one.kind).read(got); got != nil && back != one.choice {
			t.Errorf("%s %s is read as %q", one.kind, one.choice, back)
		}
	}
}

func TestWhatCannotBeSet(t *testing.T) {
	t.Setenv("DBUS_SESSION_BUS_ADDRESS", "unix:path=/dev/null")
	for _, one := range [][]string{{"set"}, {"set", "camera", "maybe", "a"}, {"set", "notices", "ask", "a"},
		{"set", "documents", "no", "a"}, {"set", "sharing", "no", "a"}, {"list"}} {
		if err := run(one, nil, nil); err == nil {
			t.Errorf("%q was taken", one)
		}
	}
}
