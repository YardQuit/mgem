// SPDX-License-Identifier: GPL-3.0-or-later

package main

// What is the person's own, a file in their folder that has nothing of the same name in the
// computer's, can be made from a command, changed and deleted.

import (
	"cmp"
	"errors"
	"fmt"
	"io/fs"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"unicode"

	"mgem/helpers/internal/desktop"
	"mgem/helpers/internal/shown"
)

// commandFile begins the name of a file that is made for a command, which no installed program
// and no hidden file has.
const commandFile = "mgem_command"

// longestStem is how many letters of a name go into the name of its file.
const longestStem = 40

// own reports whether a program is the person's own to change and delete: its file is in their
// folder, and deleting it would not bring one of the computer's to life.
func (f folders) own(one *found) bool {
	return f.below(stem(one.name)+".desktop") == "" && f.below(stem(one.name)) == ""
}

// ownNamed returns the program of this file name, which must be the person's own.
func (f folders) ownNamed(given string) (*found, error) {
	one, err := f.named(given)
	if err == nil && !f.own(one) {
		err = fmt.Errorf("%s is the computer's, and can only be switched off and on.", f.title(one))
	}
	return one, err
}

// findProgram returns what runs a program that is told by its name alone: the name where
// systemd finds it, or the whole path where only the login does.
func (f folders) findProgram(name string) (string, bool) {
	for _, folder := range filepath.SplitList(variable(f.environment, "PATH")) {
		if runs(filepath.Join(folder, name)) {
			return name, true
		}
	}
	path, err := exec.LookPath(name)
	return path, err == nil && filepath.IsAbs(path)
}

// runs reports whether there is a file at path that can be run.
func runs(path string) bool {
	info, err := os.Stat(path)
	return err == nil && !info.IsDir() && info.Mode()&0o111 != 0
}

// command returns the words of a typed line, with the program as it is to be written.
func (f folders) command(line string) ([]string, error) {
	command, err := words(line)
	if err != nil {
		return nil, err
	}
	program := command[0]
	said := shown.Text(program, longestName, 1)
	switch {
	case home(program):
		program = variable(f.environment, "HOME") + strings.TrimPrefix(program, "~")
		fallthrough
	case filepath.IsAbs(program):
		if !runs(program) {
			return nil, fmt.Errorf("There is no program %s that can be run.", said)
		}
	case strings.Contains(program, "/"):
		return nil, fmt.Errorf("%s is not a whole path: begin it with / or ~/.", said)
	default:
		found, ok := f.findProgram(program)
		if !ok {
			return nil, fmt.Errorf("The program %s was not found.", said)
		}
		program = found
	}
	command[0] = program
	return command, nil
}

// checkedName returns a name that a line of the page can have, without the blanks around it.
func checkedName(name string) (string, error) {
	name = strings.TrimSpace(name)
	switch {
	case name == "":
		return "", errors.New("There is no name.")
	case len([]rune(name)) > longestName:
		return "", errors.New("The name is too long.")
	case strings.ContainsFunc(name, unprintable):
		return "", errors.New("The name has a line break or another sign that cannot be typed.")
	}
	return name, nil
}

// free fails where another line than the one of the file skip has this name.
func (f folders) free(name, skip string) error {
	all, err := f.all()
	if err != nil {
		return err
	}
	for _, one := range all {
		if one.name != skip && strings.EqualFold(f.title(one), name) {
			return fmt.Errorf("Something that starts at login is called %s already.", name)
		}
	}
	return nil
}

// inFile returns a text as a value of a .desktop file.
func inFile(text string) string { return strings.ReplaceAll(text, `\`, `\\`) }

// newFile returns a name for the file of a command that no file has in any of the folders.
func (f folders) newFile(name string) string {
	kept := strings.Map(func(r rune) rune {
		if r <= unicode.MaxASCII && (unicode.IsLetter(r) || unicode.IsDigit(r)) {
			return unicode.ToLower(r)
		}
		return '_'
	}, name)
	parts := strings.FieldsFunc(kept, func(r rune) bool { return r == '_' })
	base := commandFile
	if joined := strings.Join(parts, "_"); joined != "" {
		base += "_" + joined[:min(len(joined), longestStem)]
	}
	for number := 1; ; number++ {
		stem := base
		if number > 1 {
			stem = fmt.Sprintf("%s_%d", base, number)
		}
		// A file without the ending counts for systemd too.
		taken := false
		for _, folder := range f.autostart {
			taken = taken || desktop.Exists(filepath.Join(folder, stem)) ||
				desktop.Exists(filepath.Join(folder, stem+".desktop"))
		}
		if !taken {
			return stem + ".desktop"
		}
	}
}

// starts fails where systemd would not start the program from this text of a file of the
// person's folder.
func (f folders) starts(file, text, title string) error {
	on := desktop.Parse(text).Without("Hidden")
	judged, err := f.judge(map[string]*string{file: &on})
	if err != nil {
		return err
	}
	if one, starts := judged[stem(file)]; !starts || one.place != 0 || one.lost != "" {
		return fmt.Errorf("%s cannot be started at login.", title)
	}
	return nil
}

// addCommand has a command start at login under a name.
func (f folders) addCommand(name, line string) error {
	name, err := checkedName(name)
	if err != nil {
		return err
	}
	command, err := f.command(line)
	if err != nil {
		return err
	}
	value, err := execValue(command)
	if err != nil {
		return err
	}
	unlock, err := f.lock()
	if err != nil {
		return err
	}
	defer unlock()
	if err := f.free(name, ""); err != nil {
		return err
	}
	file := f.newFile(name)
	text := desktop.Group + "\nType=Application\nName=" + inFile(name) + "\nExec=" + value + "\n"
	if err := f.starts(file, text, name); err != nil {
		return err
	}
	return f.write(file, text)
}

// shownLine returns the command of a file as the person is to see and change it. One that
// cannot be typed is shown as it stands.
func shownLine(file desktop.Entry) string {
	if line, ok := typed(execWords(file.Value("Exec"))); ok {
		return line
	}
	return shown.Text(file.Value("Exec"), longestLine, 1)
}

// change gives a program of the person's own another name and command. What is as it was
// shown stays as it stands in the file, and so does all else. A Flatpak could have the desktop
// portal write the file anew and undo the change, so it then has to ask, as after off.
func (f folders) change(given, name, line string) error {
	unlock, err := f.lock()
	if err != nil {
		return err
	}
	defer unlock()
	one, err := f.ownNamed(given)
	if err != nil {
		return err
	}
	path := filepath.Join(f.autostart[0], one.name)
	file, err := desktop.Read(path)
	if err != nil {
		return fmt.Errorf("%s cannot be read, so it is left as it is.", path)
	}
	// The new values of keys of the file, and the keys that are to go.
	values := map[string]string{}
	title := f.title(one)
	if strings.TrimSpace(name) != title {
		if title, err = checkedName(name); err != nil {
			return err
		}
		if err := f.free(title, one.name); err != nil {
			return err
		}
		values[file.Localized("Name", f.language)] = inFile(title)
	}
	var gone []string
	if line != shownLine(file) {
		command, err := f.command(line)
		if err != nil {
			return err
		}
		if values["Exec"], err = execValue(command); err != nil {
			return err
		}
		// TryExec asks for the program that was there before. Once that is removed, it would keep another
		// one from starting.
		if before := execWords(file.Value("Exec")); len(before) == 0 || before[0] != command[0] {
			gone = []string{"TryExec"}
		}
	}
	if len(values) == 0 {
		return nil
	}
	text := desktop.Parse(file.Without(gone...)).With(values)
	if err := f.starts(one.name, text, title); err != nil {
		return err
	}
	// Read before the file is written, which says what was there.
	leave := leaveOf(flatpakID(one))
	defer leave.close()
	if err := f.write(one.name, text); err != nil {
		return err
	}
	if err := f.haveAsk(leave, one.name, text); err != nil {
		return err
	}
	if leave.err != nil {
		return madeAnyway(fmt.Sprintf("%s is changed, but may be written anew: %s", title, leave.why()))
	}
	return nil
}

// delete removes the file of a program of the person's own, and never what a link there leads
// to. A Flatpak could have the desktop portal write the file anew, so it has to ask from now on.
func (f folders) delete(given string) error {
	unlock, err := f.lock()
	if err != nil {
		return err
	}
	defer unlock()
	one, err := f.ownNamed(given)
	if err != nil {
		return err
	}
	leave := leaveOf(flatpakID(one))
	defer leave.close()
	if err := remove(filepath.Join(f.autostart[0], one.name)); err != nil {
		return err
	}
	if leave.value != "no" && leave.value != "ask" {
		leave.set("ask")
	}
	if leave.err != nil {
		return fmt.Errorf("%s is deleted, but may add itself again: %s", f.title(one), leave.why())
	}
	return nil
}

// remove deletes a file or a link, and nothing else.
func remove(path string) error {
	info, err := os.Lstat(path)
	if err != nil {
		return err
	}
	if kind := info.Mode().Type(); kind != 0 && kind != fs.ModeSymlink {
		return fmt.Errorf("%s is no file, so it is left as it is.", path)
	}
	return os.Remove(path)
}

// title returns the name of a program as it is shown, in the person's language.
func (f folders) title(one *found) string {
	return cmp.Or(shown.Text(one.file.Value(one.file.Localized("Name", f.language)), longestName, 1),
		shown.Text(stem(one.name), longestName, 1))
}
