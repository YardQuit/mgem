// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"bytes"
	"cmp"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io/fs"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"runtime"
	"slices"
	"strconv"
	"strings"
	"syscall"
	"time"

	"mgem/helpers/internal/desktop"
)

// Which files start is not judged here but by systemd's own generator, which is what starts
// them. It is run on a view of the autostart folders, in a folder of its own.
// A test puts another in its place.
var generator = "/usr/lib/systemd/user-generators/systemd-xdg-autostart-generator"

const (
	environment = "/usr/lib/systemd/user-environment-generators/30-systemd-environment-d-generator"
	condition   = "systemd-xdg-autostart-condition"
	// What the generator says of an entry whose program it cannot find.
	noProgram = ": not generating unit, executable specified in Exec= does not exist."
)

var (
	quoted = regexp.MustCompile(`"(?:[^"\\]|\\.)*"`)
	escape = regexp.MustCompile(`\\x[0-9a-f]{2}`)
)

// verdict is what systemd makes of one program.
type verdict struct {
	// place is the number of the folder that holds the file that decides, and name its name there.
	place int
	name  string
	// lost is why it does not start although it is to, or empty: "program" where the program in Exec is not
	// where systemd looks, "masked" or "refused" where systemd will not load its unit.
	lost string
	// unit is the name of the unit that the generator made of it, without the folder, and words what
	// that unit runs, the program first.
	unit  string
	words []string
}

// systemdEnvironment returns what systemd starts its generators with, which is not what the login
// has: what the person's systemd was started with and what environment.d says.
func systemdEnvironment(ctx context.Context) ([]string, error) {
	if env := startedWith(ctx); env != nil {
		return env, nil
	}
	// The kernel does not let a program read that of a process with a capability that it has not itself, as
	// systemd may have. Then systemd is asked.
	var answer struct{ Data []string }
	out, err := exec.CommandContext(ctx, "busctl", "--user", "--json=short", "get-property", "org.freedesktop.systemd1",
		"/org/freedesktop/systemd1", "org.freedesktop.systemd1.Manager", "Environment").Output()
	if err == nil {
		err = json.Unmarshal(out, &answer)
	}
	if err != nil || len(answer.Data) == 0 {
		return nil, errors.New("systemd cannot say where it looks for what starts.")
	}
	before, err := beforeSession(os.Getenv("XDG_RUNTIME_DIR"))
	// No session of MGEM's has added anything where there is none and none has been cut off.
	if errors.Is(err, fs.ErrNotExist) && sessionState(ctx) == "inactive" {
		return answer.Data, nil
	}
	if err != nil {
		return nil, errors.New("systemd cannot say where it looks for what starts: what it had before this " +
			"session is not noted.")
	}
	return append(answer.Data, before...), nil
}

// startedWith returns the environment of the generators from that of systemd's process, or nil
// where that cannot be read.
func startedWith(ctx context.Context) []string {
	manager, err := exec.CommandContext(ctx, "systemctl", "show", "--property=MainPID", "--value",
		fmt.Sprintf("user@%d.service", os.Getuid())).Output()
	if err != nil {
		return nil
	}
	data, err := os.ReadFile("/proc/" + strings.TrimSpace(string(manager)) + "/environ")
	if err != nil || len(data) == 0 {
		return nil
	}
	env := strings.Split(strings.TrimRight(string(data), "\x00"), "\x00")
	reader := exec.CommandContext(ctx, environment)
	reader.Env = env
	if more, err := reader.Output(); err == nil {
		env = append(env, strings.Split(strings.TrimSpace(string(more)), "\n")...)
	}
	return env
}

// sessionState returns what systemd says of the target of MGEM's session.
func sessionState(ctx context.Context) string {
	// It ends with an error where the target is not active, and says which way all the same.
	out, _ := exec.CommandContext(ctx, "systemctl", "--user", "is-active", "mgem-session.target").Output()
	return strings.TrimSpace(string(out))
}

// beforeSession returns the variables that bin/mgem-session has added the login's folders to, as
// systemd had them before. The generators do not get what was added.
func beforeSession(runtime string) ([]string, error) {
	data, err := os.ReadFile(filepath.Join(runtime, "mgem-folders.before"))
	if err != nil {
		return nil, err
	}
	var env []string
	// Three lines for each: the name, what systemd had and what was made of it.
	lines := strings.Split(string(data), "\n")
	for i := 0; i+1 < len(lines); i += 3 {
		value := lines[i+1]
		if odd, is := strings.CutPrefix(value, "$'"); is {
			value = strings.NewReplacer(`\\`, `\`, `\'`, `'`).Replace(strings.TrimSuffix(odd, "'"))
		}
		if value != "" {
			env = append(env, lines[i]+"="+value)
		}
	}
	return env, nil
}

// variable returns the value of a variable in an environment, the last that is there.
func variable(env []string, name string) string {
	for _, one := range slices.Backward(env) {
		if value, found := strings.CutPrefix(one, name+"="); found {
			return value
		}
	}
	return ""
}

// stem returns what systemd tells one autostart file from another by.
func stem(name string) string { return strings.TrimSuffix(name, ".desktop") }

// unescaped returns a name as it was before systemd made it part of a unit's name.
func unescaped(name string) string {
	return escape.ReplaceAllStringFunc(name, func(found string) string {
		number, _ := strconv.ParseUint(found[2:], 16, 8)
		return string([]byte{byte(number)})
	})
}

// judge returns the programs that start on this desktop or would if their program were there,
// by the stems of their files. A file of the person's folder that changed names is judged with
// that text, and left out where the text is nil.
func (f folders) judge(changed map[string]*string) (map[string]verdict, error) {
	root, err := os.MkdirTemp(cmp.Or(os.Getenv("XDG_RUNTIME_DIR"), os.TempDir()), "mgem-autostart-*")
	if err != nil {
		return nil, err
	}
	defer os.RemoveAll(root)
	view := make([]string, len(f.autostart))
	for place, folder := range f.autostart {
		view[place] = filepath.Join(root, strconv.Itoa(place))
		into := filepath.Join(view[place], "autostart")
		if err := os.MkdirAll(into, 0o700); err != nil {
			return nil, err
		}
		names := map[string]*string{}
		entries, _ := os.ReadDir(folder)
		for _, one := range entries {
			names[one.Name()] = nil
		}
		if place == 0 {
			for name, text := range changed {
				names[name] = text
			}
		}
		for name, text := range names {
			path := filepath.Join(into, name)
			_, given := changed[name]
			switch {
			case place == 0 && text != nil:
				err = os.WriteFile(path, []byte(*text), 0o600)
			case place == 0 && given:
			default:
				err = os.Symlink(filepath.Join(folder, name), path)
			}
			if err != nil {
				return nil, err
			}
		}
	}
	units := filepath.Join(root, "units")
	var said bytes.Buffer
	// One file can keep the generator busy for minutes. It also ends when this program does.
	ctx, cancel := context.WithTimeout(f.stop, f.limit)
	defer cancel()
	run := exec.CommandContext(ctx, f.generator, units, units, units)
	run.SysProcAttr = &syscall.SysProcAttr{Pdeathsig: syscall.SIGKILL}
	run.WaitDelay = time.Second
	run.Env = append(slices.Clone(f.environment), "XDG_CONFIG_HOME="+view[0], "XDG_CONFIG_DIRS="+strings.Join(view[1:], ":"),
		"SYSTEMD_LOG_LEVEL=info", "SYSTEMD_LOG_TARGET=console", "SYSTEMD_LOG_COLOR=0")
	run.Stderr = &said
	if err := os.Mkdir(units, 0o700); err != nil {
		return nil, err
	}
	// The signal for its end comes when the thread that started it ends.
	runtime.LockOSThread()
	err = run.Run()
	runtime.UnlockOSThread()
	if ctx.Err() == context.DeadlineExceeded {
		return nil, fmt.Errorf("systemd has not said what starts within %v.", f.limit)
	}
	if err != nil {
		return nil, errors.New("systemd cannot say what starts: " + err.Error())
	}
	found := map[string]verdict{}
	// Returns where a file of the view is.
	where := func(path string) (verdict, bool) {
		below, err := filepath.Rel(root, path)
		if err != nil {
			return verdict{}, false
		}
		number, name, _ := strings.Cut(below, "/autostart/")
		place, err := strconv.Atoi(number)
		return verdict{place: place, name: name}, err == nil && name != ""
	}
	files, _ := filepath.Glob(filepath.Join(units, "*.service"))
	for _, file := range files {
		data, err := os.ReadFile(file)
		if err != nil {
			return nil, err
		}
		unit, is := strings.CutSuffix(filepath.Base(file), "@autostart.service")
		if !is {
			continue
		}
		name := unescaped(strings.TrimPrefix(unit, "app-"))
		var one verdict
		known, shownHere := false, true
		var words []string
		for line := range strings.Lines(string(data)) {
			line = strings.TrimSuffix(line, "\n")
			if command, is := strings.CutPrefix(line, "ExecStart=:"); is {
				words = unitWords(command)
			}
			if path, is := strings.CutPrefix(line, "SourcePath="); is {
				one, known = where(strings.ReplaceAll(path, "%%", "%"))
			}
			// The other conditions are about how a program of GNOME or KDE is set up just now.
			if command, is := strings.CutPrefix(line, "ExecCondition="); is {
				program, rest, _ := strings.Cut(command, " ")
				if filepath.Base(program) == condition {
					var given []string
					for _, word := range quoted.FindAllString(rest, -1) {
						text, err := strconv.Unquote(word)
						if err != nil {
							text = strings.Trim(word, `"`)
						}
						given = append(given, text)
					}
					shownHere = f.shownHere(program, given...)
				}
			}
		}
		// A file name with a line break in it does not come through in SourcePath; the unit's name does.
		if !known || stem(one.name) != name {
			one = f.place(name)
		}
		if shownHere {
			one.unit, one.words = filepath.Base(file), words
			found[name] = one
		}
	}
	for line := range strings.Lines(said.String()) {
		path, is := strings.CutSuffix(strings.TrimSuffix(line, "\n"), noProgram)
		if one, known := where(path); is && known {
			file, err := desktop.Read(path)
			if err == nil && f.shownHere(filepath.Join("/usr/lib/systemd", condition),
				strings.ReplaceAll(file.Value("OnlyShowIn"), ";", ":"), strings.ReplaceAll(file.Value("NotShowIn"), ";", ":")) {
				one.lost = "program"
				found[stem(one.name)] = one
			}
		}
	}
	return found, nil
}

// unitWords returns the words of a command line of a unit that the generator made, as systemd
// runs them: a word with quotes has the escapes of C, of which one that is none keeps its
// backslash, and "%%" stands for "%".
func unitWords(line string) []string {
	var found []string
	for line = strings.TrimLeft(line, " "); line != ""; line = strings.TrimLeft(line, " ") {
		rest, quoted := strings.CutPrefix(line, `"`)
		if !quoted {
			word, after, _ := strings.Cut(line, " ")
			found, line = append(found, strings.ReplaceAll(word, "%%", "%")), after
			continue
		}
		var word strings.Builder
		for rest != "" && rest[0] != '"' {
			if len(rest) > 1 && (rest[:2] == `\"` || rest[:2] == `\'`) {
				word.WriteByte(rest[1])
				rest = rest[2:]
				continue
			}
			r, multibyte, after, err := strconv.UnquoteChar(rest, 0)
			switch {
			case err != nil:
				word.WriteByte(rest[0])
				after = rest[1:]
			case multibyte:
				word.WriteRune(r)
			default:
				word.WriteByte(byte(r))
			}
			rest = after
		}
		found = append(found, strings.ReplaceAll(word.String(), "%%", "%"))
		line = strings.TrimPrefix(rest, `"`)
	}
	return found
}

// place returns the file that decides for this stem.
func (f folders) place(name string) verdict {
	for place, folder := range f.autostart {
		for _, file := range []string{name + ".desktop", name} {
			if desktop.Exists(filepath.Join(folder, file)) {
				return verdict{place: place, name: file}
			}
		}
	}
	return verdict{name: name + ".desktop"}
}

// refused marks those whose unit systemd will not load: one that the person has masked, or one that
// what is in its .desktop file has made invalid. A unit that systemd has not read yet is left as it is.
func (f folders) refused(all map[string]*found) {
	units := map[string]*found{}
	words := []string{"--user", "show", "--property=Id", "--property=LoadState", "--"}
	for _, one := range all {
		if one.unit != "" {
			units[one.unit] = one
			words = append(words, one.unit)
		}
	}
	if len(units) == 0 {
		return
	}
	out, err := exec.CommandContext(f.stop, "systemctl", words...).Output()
	if err != nil {
		return
	}
	for block := range strings.SplitSeq(string(out), "\n\n") {
		env := strings.Split(strings.TrimSpace(block), "\n")
		one := units[variable(env, "Id")]
		if one == nil {
			continue
		}
		switch variable(env, "LoadState") {
		case "masked":
			one.lost = "masked"
		case "bad-setting", "error":
			one.lost = "refused"
		}
	}
}

// shownHere asks systemd whether what is for these desktops, and not for those, is for this one.
func (f folders) shownHere(program string, lists ...string) bool {
	ask := exec.CommandContext(f.stop, program, lists...)
	ask.Env = append(os.Environ(), "XDG_CURRENT_DESKTOP="+f.desktops)
	return ask.Run() == nil
}
