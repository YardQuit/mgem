// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"strings"
	"unicode"
)

// lookalikes puts a letter of a to z for each Cyrillic and Greek one that looks like it, and one for those of a to z
// and the digits that are hard to tell apart.
var lookalikes = strings.NewReplacer(pairs(
	"АаΑα", "a", "ВЬьΒ", "b", "СсϹϲ", "c", "ԁ", "d", "ЕеЁёΕε", "e", "ɡ", "g", "НһΗ", "h",
	"ІіЇїӀӏΙιıI1|!Ll", "i", "Јј", "j", "КкΚκ", "k", "МмΜ", "m", "ΝпηՈո", "n", "ОоΟοσ0", "o", "РрΡρ", "p", "ԛ", "q", "г", "r",
	"Ѕѕ", "s", "ТтΤτ", "t", "υ", "u", "ѴѵΝν", "v", "ԜԝωѡѠ", "w", "ХхΧχ", "x", "УуүҮΥγ", "y", "Ζ", "z")...)

func pairs(letters ...string) []string {
	var all []string
	for at := 0; at < len(letters); at += 2 {
		for _, letter := range letters[at] {
			all = append(all, string(letter), letters[at+1])
		}
	}
	return all
}

// alike returns the same text for names that look alike: without marks, spaces and signs, and in small letters of a
// to z where there are any that look so.
func alike(name string) string {
	name = strings.Map(func(r rune) rune {
		// The wide forms of ASCII.
		if r >= 0xff01 && r <= 0xff5e {
			r -= 0xfee0
		}
		if r != '|' && r != '!' && !unicode.IsLetter(r) && !unicode.IsDigit(r) {
			return -1
		}
		return r
	}, name)
	return strings.ToLower(lookalikes.Replace(name))
}
