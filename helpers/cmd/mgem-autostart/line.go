// SPDX-License-Identifier: GPL-3.0-or-later

package main

// A command has two forms here: the line as a person types it in a terminal, and the value of
// Exec in a .desktop file, as systemd's generator takes it. Both stand for a list of words, the
// program first. A line is only taken where the words that are run are the ones that a terminal
// would run, so there is no shell between: what only a shell understands is refused.

import (
	"errors"
	"fmt"
	"slices"
	"strconv"
	"strings"
	"unicode"
)

// longestLine is how many letters a command that is typed can have.
const longestLine = 4000

// unprintable reports whether a letter cannot be typed and seen: it could break a line of a
// file, or turn the text around it.
func unprintable(r rune) bool {
	return unicode.IsControl(r) || unicode.In(r, unicode.Zl, unicode.Zp, unicode.Bidi_Control)
}

// home reports whether a word begins at the person's home folder, as systemd reads it.
func home(word string) bool { return word == "~" || strings.HasPrefix(word, "~/") }

// words splits a line as a terminal does. A word that begins with "~/" or is "~" stands as it
// is, since systemd puts the home folder there.
func words(line string) ([]string, error) {
	if len([]rune(line)) > longestLine {
		return nil, errors.New("The command is too long.")
	}
	if strings.ContainsFunc(line, func(r rune) bool { return r != '\t' && unprintable(r) }) {
		return nil, errors.New("The command has a line break or another sign that cannot be typed.")
	}
	var found []string
	var word strings.Builder
	// begun is that there is a word, which can be an empty one; tilde that it began with a "~" that counts.
	begun, tilde := false, false
	end := func() error {
		if !begun {
			return nil
		}
		text := word.String()
		if home(text) && !tilde {
			return fmt.Errorf("%s in quotes cannot be run as it stands: write the whole path.", text)
		}
		found = append(found, text)
		word.Reset()
		begun, tilde = false, false
		return nil
	}
	letters := []rune(line)
	var quote rune
	for i := 0; i < len(letters); i++ {
		r := letters[i]
		next := rune(0)
		if i+1 < len(letters) {
			next = letters[i+1]
		}
		switch {
		case quote != 0 && r == quote:
			quote = 0
		case quote == '\'':
			word.WriteRune(r)
		case r == '$' || r == '`':
			return nil, fmt.Errorf("%c is not understood here, as no shell runs the command. Write the whole "+
				"path or the value itself.", r)
		case quote == '"' && r == '\\' && strings.ContainsRune("$`\"\\", next):
			word.WriteRune(next)
			i++
		case quote == '"':
			word.WriteRune(r)
		case r == ' ' || r == '\t':
			if err := end(); err != nil {
				return nil, err
			}
		case r == '\'' || r == '"':
			quote, begun = r, true
		case r == '\\':
			if next == 0 {
				return nil, errors.New("The command ends with a backslash.")
			}
			word.WriteRune(next)
			begun = true
			i++
		case strings.ContainsRune("|&;<>()", r):
			return nil, fmt.Errorf("%c needs a shell, and none runs the command. Put it in quotes if it is part "+
				"of a word.", r)
		case strings.ContainsRune("*?[{", r) || r == '#' && !begun:
			return nil, fmt.Errorf("%c means something to a shell, and none runs the command. Put it in quotes.", r)
		case r == '~' && !begun:
			if next != 0 && !strings.ContainsRune("/ \t", next) {
				return nil, errors.New("Only ~/ stands for a home folder here: write the whole path.")
			}
			word.WriteRune(r)
			begun, tilde = true, true
		case r == '~' && strings.HasSuffix(word.String(), "="):
			return nil, errors.New("~ is not understood after =: write the whole path.")
		default:
			if r == '=' && len(found) == 0 && begun && isVariable(word.String()) {
				return nil, errors.New("A variable before the program needs a shell. Begin with env instead.")
			}
			word.WriteRune(r)
			begun = true
		}
	}
	if quote != 0 {
		return nil, fmt.Errorf("A %c is not closed.", quote)
	}
	if err := end(); err != nil {
		return nil, err
	}
	if len(found) == 0 || found[0] == "" {
		return nil, errors.New("There is no command.")
	}
	return found, nil
}

// isVariable reports whether a text can be the name of a variable of a shell.
func isVariable(name string) bool {
	return !strings.ContainsFunc(name, func(r rune) bool {
		return r != '_' && (r > unicode.MaxASCII || !unicode.IsLetter(r) && !unicode.IsDigit(r))
	})
}

// plain reports whether a word can stand without quotes, in a terminal and in Exec alike.
func plain(word string) bool {
	return word != "" && !strings.ContainsFunc(word, func(r rune) bool {
		return !unicode.IsLetter(r) && !unicode.IsDigit(r) && !strings.ContainsRune("_@%+=:,./-", r)
	})
}

// execValue returns words as the value of Exec. The generator undoes the escapes of the file,
// then those of the quotes, then those of C in each word, so one backslash takes eight. A "$"
// or a backquote does not come through: systemd gets it with a backslash before it.
func execValue(command []string) (string, error) {
	written := make([]string, len(command))
	for i, word := range command {
		if strings.ContainsAny(word, "$`") {
			return "", errors.New("A $ or ` does not get through to a program that is started at login.")
		}
		doubled := strings.ReplaceAll(word, "%", "%%")
		if plain(word) || home(word) && plain("x"+word[1:]) {
			written[i] = doubled
			continue
		}
		written[i] = `"` + strings.NewReplacer(`\`, `\\\\\\\\`, `"`, `\\"`).Replace(doubled) + `"`
	}
	return strings.Join(written, " "), nil
}

// codes are the words of Exec for files and the like, which systemd leaves out.
var codes = []string{"%f", "%F", "%u", "%U", "%d", "%D", "%n", "%N", "%i", "%c", "%k", "%v", "%m"}

// execWords returns the words that systemd runs for a value of Exec, whose escapes of the file
// are undone.
func execWords(value string) []string {
	var found []string
	var word strings.Builder
	begun := false
	var quote rune
	escaped := false
	end := func() {
		if begun && !slices.Contains(codes, word.String()) {
			found = append(found, cEscapes(strings.ReplaceAll(word.String(), "%%", "%")))
		}
		word.Reset()
		begun = false
	}
	for _, r := range value {
		switch {
		case escaped:
			word.WriteRune(r)
			escaped = false
		case r == '\\':
			escaped, begun = true, true
		case quote != 0 && r == quote:
			quote = 0
		case quote != 0:
			word.WriteRune(r)
		case r == '"' || r == '\'':
			quote, begun = r, true
		case strings.ContainsRune(" \t\r\n", r):
			end()
		default:
			word.WriteRune(r)
			begun = true
		}
	}
	end()
	return found
}

// cEscapes undoes the escapes of C. Of one that is none, the backslash goes.
func cEscapes(word string) string {
	var out strings.Builder
	for word != "" {
		if rest, is := strings.CutPrefix(word, `\s`); is {
			out.WriteByte(' ')
			word = rest
			continue
		}
		if r, _, rest, err := strconv.UnquoteChar(word, 0); err == nil {
			out.WriteRune(r)
			word = rest
			continue
		}
		if word[0] == '\\' && len(word) > 1 {
			word = word[1:]
		}
		out.WriteByte(word[0])
		word = word[1:]
	}
	return out.String()
}

// typed returns words as they are typed in a terminal, so that words gives them back. It is
// false where a word has what cannot be typed.
func typed(command []string) (string, bool) {
	written := make([]string, len(command))
	for i, word := range command {
		if strings.ContainsFunc(word, unprintable) {
			return "", false
		}
		before := ""
		// The "~" stays outside the quotes, where a terminal puts the home folder in its place.
		if home(word) {
			before, word = "~", word[1:]
			if word != "" {
				before, word = "~/", word[1:]
			}
		}
		switch {
		case plain(word) || before != "" && word == "":
		case !strings.Contains(word, "'"):
			word = "'" + word + "'"
		default:
			word = `"` + strings.NewReplacer(`\`, `\\`, `"`, `\"`, "$", `\$`, "`", "\\`").Replace(word) + `"`
		}
		written[i] = before + word
	}
	return strings.Join(written, " "), true
}
