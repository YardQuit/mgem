// SPDX-License-Identifier: GPL-3.0-or-later

package shown

import (
	"strings"
	"testing"
	"unicode/utf8"
)

func TestText(t *testing.T) {
	for given, want := range map[string]string{
		"  a \t b ":                        "a b",
		"a\r\nb\rc\u2028d":                 "a\nb\nc\nd",
		"a\n\n\n\nb\n\n":                   "a\n\nb",
		"a\x00\x1b[31m\u202eb\u200b\u2066": "a[31mb",
		"a\xffb":                           "ab",
		"a\u3164\u2800\U000e0041":          "a",
		"e\u0301\u0301\u0301\u0301\u0301":  "e\u0301\u0301\u0301",
		"<img src='http://x/'> &amp;":      "<img src='http://x/'> &amp;",
		"räksmörgås 日本 🙂":                  "räksmörgås 日本 🙂",
		"1\n2\n3\n4\n5\n6":                 "1\n2\n3\n4\n5 6…",
	} {
		if got := Text(given, 30, 5); got != want {
			t.Errorf("%q: %q, not %q", given, got, want)
		}
	}
	if got := Text("one\ntwo", 30, 1); got != "one two" {
		t.Errorf("on one line: %q", got)
	}
	long := Text(strings.Repeat("å", 1<<20), 30, 5)
	if utf8.RuneCountInString(long) != 30 || !strings.HasSuffix(long, "…") {
		t.Errorf("a long text: %q", long)
	}
	if got := Text(strings.Repeat("\n", 1000)+"a", 200, 1); got != "a" {
		t.Errorf("after much that is empty: %q", got)
	}
}
