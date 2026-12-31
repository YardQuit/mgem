// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"regexp"
	"strconv"
	"strings"

	"mgem/helpers/internal/shown"
)

// longestDetail is how many letters of what passwd says are shown.
const longestDetail = 200

// refusal is why a new password was not taken.
type refusal struct {
	// Reason is one of those in reasons, "signs" for one that passwd would not read whole, "other", or empty.
	Reason string `json:"reason"`
	Least  int    `json:"least"`
	Detail string `json:"detail"`
}

// reasons has what the parts of PAM say of a new password: libpwquality and cracklib, pam_unix and pam_pwhistory. The
// first that fits counts.
var reasons = []struct {
	name  string
	words *regexp.Regexp
}{
	{"used", regexp.MustCompile(`already used`)},
	{"same", regexp.MustCompile(`same as the old|unchanged$|case changes only|rotated|too similar`)},
	{"name", regexp.MustCompile(`user ?name|real name|password entry`)},
	{"short", regexp.MustCompile(`shorter than|too short|longer password`)},
	{"word", regexp.MustCompile(`dictionary word|forbidden words`)},
	{"regular", regexp.MustCompile(`palindrome|simplistic|different characters|same consecutive|same characters|same class|sequence|whitespace`)},
	{"kinds", regexp.MustCompile(`digits|uppercase|lowercase|non-alphanumeric|character classes`)},
}

var (
	present = regexp.MustCompile(`^(\(?current\)?|old|present|existing)\b.*password`)
	again   = regexp.MustCompile(`^(retype|re-?enter|repeat|confirm|verify)\b|password again`)
	fresh   = regexp.MustCompile(`^(enter |choose )?(a |the )?new\b.*password`)
	early   = regexp.MustCompile(`wait longer`)
	least   = regexp.MustCompile(`shorter than (\d{1,3}) `)
)

// kindOf returns what passwd asks for at the end of what it has said: "present", "new" or "again", "unknown" for a line
// that has begun and is none of those, and an empty text when it asks for nothing.
func kindOf(said string) string {
	question := strings.ToLower(strings.TrimSpace(said[strings.LastIndexByte(said, '\n')+1:]))
	switch {
	case question == "":
		return ""
	case !strings.HasSuffix(question, ":"):
		return "unknown"
	case again.MatchString(question):
		return "again"
	case present.MatchString(question):
		return "present"
	case fresh.MatchString(question):
		return "new"
	}
	return "unknown"
}

// verdict returns why the last answer, to a question of this kind, led to nothing, from what passwd said after it.
func verdict(last, said string) state {
	why := reason(said)
	lower := strings.ToLower(said)
	switch {
	case early.MatchString(lower):
		return state{Trouble: "early"}
	case last == "present" && why == refusal{}:
		return state{Trouble: "present"}
	case last == "again" && strings.Contains(lower, "not match"):
		return state{Trouble: "differ"}
	case last == "new" && why == refusal{}:
		return state{Trouble: "refused", refusal: refusal{Reason: "other"}}
	case last == "new", last == "again" && why.Reason != "" && why.Reason != "other":
		return state{Trouble: "refused", refusal: why}
	}
	return state{Trouble: "unable", refusal: why}
}

// reason returns the refusal in what passwd said, from the last line that is about the password. What passwd adds
// itself at its end tells nothing.
func reason(said string) refusal {
	var found refusal
	for line := range strings.Lines(said) {
		line = strings.TrimSpace(line)
		text, bad := strings.CutPrefix(line, "BAD PASSWORD: ")
		lower := strings.ToLower(text)
		if line == "" || strings.HasPrefix(line, "passwd: ") || strings.HasPrefix(line, "/") || kindOf(line) != "unknown" {
			continue
		}
		one := refusal{Reason: "other", Detail: shown.Text(text, longestDetail, 1)}
		for _, known := range reasons {
			if known.words.MatchString(lower) {
				one = refusal{Reason: known.name}
				break
			}
		}
		if number := least.FindStringSubmatch(lower); number != nil && one.Reason == "short" {
			one.Least, _ = strconv.Atoi(number[1])
		}
		if bad || found.Reason == "" || found.Reason == "other" && one.Reason != "other" {
			found = one
		}
	}
	return found
}
