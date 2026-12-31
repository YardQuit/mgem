// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"encoding/json"
	"io/fs"
	"maps"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"syscall"
	"testing"
	"time"
)

// person makes a home folder with these files, by their paths in it. A text that begins with "->"
// is where a link leads. Nothing of the real home is within reach.
func person(t *testing.T, files map[string]string) homes {
	home := t.TempDir()
	t.Setenv("HOME", home)
	for _, name := range []string{"XDG_CONFIG_HOME", "XDG_STATE_HOME", "XDG_DATA_HOME"} {
		t.Setenv(name, "")
	}
	for name, text := range files {
		lay(t, filepath.Join(home, name), text)
	}
	h, err := findHomes()
	if err != nil {
		t.Fatal(err)
	}
	h.processes = filepath.Join(home, "no-processes")
	return h
}

func lay(t *testing.T, path, text string) {
	t.Helper()
	err := os.MkdirAll(filepath.Dir(path), 0o755)
	if target, link := strings.CutPrefix(text, "->"); err == nil && link {
		err = os.Symlink(target, path)
	} else if err == nil {
		err = os.WriteFile(path, []byte(text), 0o644)
	}
	if err != nil {
		t.Fatal(err)
	}
}

// files returns all files and links under a folder in the form that person takes, without what is
// put aside and the lock.
func files(t *testing.T, h homes) map[string]string {
	t.Helper()
	found := map[string]string{}
	err := filepath.WalkDir(h.home, func(path string, entry fs.DirEntry, err error) error {
		if err != nil {
			return err
		}
		if path == h.aside() {
			return fs.SkipDir
		}
		name, _ := filepath.Rel(h.home, path)
		if entry.Type()&fs.ModeSymlink != 0 {
			target, _ := os.Readlink(path)
			found[name] = "->" + target
		} else if !entry.IsDir() {
			text, _ := os.ReadFile(path)
			found[name] = string(text)
		}
		return nil
	})
	if err != nil {
		t.Fatal(err)
	}
	return found
}

func same(t *testing.T, what string, got, want map[string]string) {
	t.Helper()
	if !maps.Equal(got, want) {
		t.Errorf("%s:\n got %q\nwant %q", what, got, want)
	}
}

// do runs the program in the home of h, and answers its question.
func do(t *testing.T, h homes, answer string, arguments ...string) (int, string) {
	t.Helper()
	w, err := understand(arguments)
	if err != nil {
		t.Fatal(err)
	}
	var out strings.Builder
	switch {
	case w.undo:
		err = h.undo(w, strings.NewReader(answer), &out)
	case w.list:
		err = h.list(w, &out)
	default:
		err = h.reset(w, strings.NewReader(answer), &out)
	}
	if err != nil {
		return 1, out.String() + err.Error()
	}
	return 0, out.String()
}

const (
	settingsPath = ".config/mgem/settings.json"
	keysPath     = ".config/mgem/shortcuts.json"
	luaPath      = ".config/mgem/hyprland.lua"
)

// messy is a home with something of one's own in each part.
func messy() map[string]string {
	return map[string]string{
		settingsPath: `{"font": "Dingbats", "new": [1.50, {"b":1,"a":2}], "gap": 32, "layouts": "ru", "lockAfter": 5}`,
		keysPath:     `{"keys": {"terminal": []}}`, ".config/mgem/screens.json": `{}`, luaPath: "os.exit(1)",
		".local/share/mgem/themes/green.json": "{}", ".local/share/mgem/themes/clay.json": "{}",
		".local/state/mgem/hyprland-look.lua": "return 1", ".local/state/mgem/hyprland-keys.lua": "return 2",
		".local/state/mgem/screens-before.json": "{}", ".local/state/mgem/notices.json": "[]",
		"Documents/letter": "dear",
	}
}

func TestArguments(t *testing.T) {
	for _, arguments := range []string{"", "--yes", "nothing", "look --undo", "--undo --list", "look --json", "--list --yes", "LOOK"} {
		if _, err := understand(strings.Fields(arguments)); err == nil {
			t.Errorf("%q is taken", arguments)
		}
	}
	for _, arguments := range []string{"look", "look bar --yes", "all", "--undo --yes", "--list --json", "--help"} {
		if _, err := understand(strings.Fields(arguments)); err != nil {
			t.Errorf("%q: %v", arguments, err)
		}
	}
}

func TestAPartLeavesTheOthers(t *testing.T) {
	h := person(t, messy())
	want := messy()
	if code, said := do(t, h, "y\n", "look"); code != 0 {
		t.Fatal(said)
	}
	want[settingsPath] = `{
    "new": [
        1.50,
        {
            "b": 1,
            "a": 2
        }
    ],
    "gap": 32,
    "layouts": "ru",
    "lockAfter": 5
}
`
	delete(want, ".local/share/mgem/themes/green.json")
	delete(want, ".local/state/mgem/hyprland-look.lua")
	same(t, "after the look", files(t, h), want)
	do(t, h, "", "shortcuts", "--yes")
	delete(want, keysPath)
	delete(want, ".local/state/mgem/hyprland-keys.lua")
	same(t, "after the shortcuts", files(t, h), want)
}

func TestAllAndBackAndForth(t *testing.T) {
	h := person(t, messy())
	if code, said := do(t, h, "yes\n", "all"); code != 0 {
		t.Fatal(said)
	}
	usual := map[string]string{
		".local/share/mgem/themes/clay.json": "{}", ".local/state/mgem/notices.json": "[]", "Documents/letter": "dear",
	}
	same(t, "after all", files(t, h), usual)
	for range 2 {
		if code, said := do(t, h, "y\n", "--undo"); code != 0 {
			t.Fatal(said)
		}
		same(t, "after an undo", files(t, h), messy())
		if code, said := do(t, h, "", "--undo", "--yes"); code != 0 {
			t.Fatal(said)
		}
		same(t, "after an undo of that", files(t, h), usual)
	}
}

// What was set after a reset is not lost by an undo.
func TestUndoKeepsWhatCameSince(t *testing.T) {
	h := person(t, messy())
	do(t, h, "", "all", "--yes")
	lay(t, filepath.Join(h.home, settingsPath), "later")
	do(t, h, "", "--undo", "--yes")
	same(t, "the old ones", files(t, h), messy())
	do(t, h, "", "--undo", "--yes")
	if text := files(t, h)[settingsPath]; text != "later" {
		t.Errorf("those made since are %q", text)
	}
}

func TestNothingWithoutAYes(t *testing.T) {
	h := person(t, messy())
	for _, answer := range []string{"", "\n", "n\n", "yy\n", "perhaps\n"} {
		if code, said := do(t, h, answer, "all"); code == 0 || !strings.Contains(said, "~/.config/mgem/hyprland.lua") {
			t.Errorf("%q: %s", answer, said)
		}
	}
	same(t, "all is there", files(t, h), messy())
	if there(h.aside()) {
		t.Error("a folder was made")
	}
}

func TestNothingToDo(t *testing.T) {
	h := person(t, map[string]string{settingsPath: `{"lockAfter": 5}`})
	if code, said := do(t, h, "", "look", "bar", "shortcuts"); code != 0 || !strings.Contains(said, "already") {
		t.Error(said)
	}
	if code, said := do(t, h, "", "--undo"); code == 0 || !strings.Contains(said, "nothing to put back") {
		t.Error(said)
	}
}

func TestDamagedSettings(t *testing.T) {
	for _, text := range []string{"{", "[]", "3", "null", `{"font": "x"} more`, "\xef\xbb\xbf{}", `{"font" "x"}`} {
		h := person(t, map[string]string{settingsPath: text})
		if code, said := do(t, h, "y\n", "bar"); code != 0 || !strings.Contains(said, "mistake") {
			t.Errorf("%q: %s", text, said)
		}
		if left := files(t, h); len(left) != 0 {
			t.Errorf("%q leaves %q", text, left)
		}
		do(t, h, "", "--undo", "--yes")
		same(t, "a damaged file comes back", files(t, h), map[string]string{settingsPath: text})
	}
	h := person(t, map[string]string{settingsPath: " \n"})
	if _, said := do(t, h, "", "bar"); !strings.Contains(said, "already") {
		t.Error("an empty file has no settings: ", said)
	}
}

// A pipe or a folder in the place of the settings is moved without being read, and without waiting.
func TestOddThingsInItsPlace(t *testing.T) {
	h := person(t, nil)
	path := filepath.Join(h.home, settingsPath)
	os.MkdirAll(filepath.Dir(path), 0o755)
	if err := syscall.Mkfifo(path, 0o600); err != nil {
		t.Fatal(err)
	}
	if code, said := do(t, h, "", "look", "--yes"); code != 0 || there(path) {
		t.Error(said)
	}
	lay(t, filepath.Join(path, "within"), "text")
	if code, said := do(t, h, "", "all", "--yes"); code != 0 || there(path) {
		t.Error(said)
	}
	if code, said := do(t, h, "", "--undo", "--yes"); code != 0 {
		t.Error(said)
	}
	same(t, "the folder is back", files(t, h), map[string]string{settingsPath + "/within": "text"})
}

// Links into a store of one's own for settings, as people have them in a dotfiles folder.
func TestLinks(t *testing.T) {
	made := map[string]string{
		"dotfiles/settings.json": `{"font":"x","gap":3}`, settingsPath: "->../../dotfiles/settings.json",
		"dotfiles/keys.json": `{}`, keysPath: "->../../dotfiles/keys.json", luaPath: "->/nowhere/at/all",
	}
	h := person(t, made)
	want := maps.Clone(made)
	if code, said := do(t, h, "", "look", "--yes"); code != 0 {
		t.Fatal(said)
	}
	want[settingsPath] = "{\n    \"gap\": 3\n}\n"
	same(t, "a link gives way to a file", files(t, h), want)
	do(t, h, "", "all", "--yes")
	same(t, "all links go", files(t, h),
		map[string]string{"dotfiles/settings.json": made["dotfiles/settings.json"], "dotfiles/keys.json": `{}`})
	do(t, h, "", "--undo", "--yes")
	same(t, "and come back", files(t, h), want)
	kept, err := os.Readlink(filepath.Join(h.aside(), h.folders()[len(h.folders())-1], "settings.json"))
	if err != nil || kept != "../../dotfiles/settings.json" {
		t.Errorf("the link is kept as %q, %v", kept, err)
	}
}

func TestTheFolderIsALink(t *testing.T) {
	made := map[string]string{
		"dotfiles/mgem/settings.json": `{"font":"x"}`, "dotfiles/mgem/hyprland.lua": "x", ".config/mgem": "->../dotfiles/mgem",
		".local/state/mgem/region": "sv_SE\n",
	}
	h := person(t, made)
	if code, said := do(t, h, "", "look", "--yes"); code == 0 || !strings.Contains(said, "mgem reset all") {
		t.Error(said)
	}
	same(t, "a part changes nothing", files(t, h), made)
	if code, said := do(t, h, "", "all", "--yes"); code != 0 {
		t.Fatal(said)
	}
	same(t, "all moves the link", files(t, h),
		map[string]string{"dotfiles/mgem/settings.json": `{"font":"x"}`, "dotfiles/mgem/hyprland.lua": "x"})
	if !isFolder(h.config) {
		t.Error("there is no folder for settings")
	}
	lay(t, filepath.Join(h.home, settingsPath), "later")
	for range 2 {
		if code, said := do(t, h, "", "--undo", "--yes"); code != 0 {
			t.Fatal(said)
		}
		same(t, "the link is back", files(t, h), made)
		if code, said := do(t, h, "", "--undo", "--yes"); code != 0 {
			t.Fatal(said)
		}
		if got := files(t, h); got[settingsPath] != "later" || got["dotfiles/mgem/settings.json"] != `{"font":"x"}` {
			t.Errorf("the folder is not back: %q", got)
		}
	}
}

// A folder is not copied but moved out of what is put aside, and has to find its way back there.
func TestAFolderThatCannotComeBack(t *testing.T) {
	noRoot(t)
	made := map[string]string{"dotfiles/settings.json": "{}", ".config/mgem": "->../dotfiles"}
	h := person(t, made)
	do(t, h, "", "all", "--yes")
	lay(t, filepath.Join(h.home, settingsPath), "later")
	do(t, h, "", "--undo", "--yes")
	os.Chmod(filepath.Dir(h.config), 0o500)
	code, said := do(t, h, "", "--undo", "--yes")
	os.Chmod(filepath.Dir(h.config), 0o700)
	if code == 0 {
		t.Error(said)
	}
	same(t, "nothing has changed", files(t, h), made)
	do(t, h, "", "--undo", "--yes")
	if files(t, h)[settingsPath] != "later" {
		t.Error("the folder is lost")
	}
}

func noRoot(t *testing.T) {
	if os.Getuid() == 0 {
		t.Skip("root can write anywhere")
	}
}

// A folder that cannot be written to stops it, and what was moved before that comes back.
func TestReadOnlyFolders(t *testing.T) {
	noRoot(t)
	for _, folder := range []string{".local/state/mgem", ".config/mgem", ".local/share/mgem/themes"} {
		for _, wished := range []string{"all", "look"} {
			h := person(t, messy())
			shut := filepath.Join(h.home, folder)
			os.Chmod(shut, 0o500)
			code, said := do(t, h, "", wished, "--yes")
			os.Chmod(shut, 0o700)
			if code == 0 || !strings.Contains(said, "nothing was changed") {
				t.Errorf("%s in %s: %s", wished, folder, said)
			}
			same(t, wished+" with "+folder+" shut", files(t, h), messy())
			if left := h.folders(); len(left) > 0 {
				t.Errorf("%s in %s leaves %q", wished, folder, left)
			}
		}
	}
	h := person(t, messy())
	do(t, h, "", "all", "--yes")
	after := files(t, h)
	os.Chmod(h.config, 0o500)
	if code, said := do(t, h, "", "--undo", "--yes"); code == 0 {
		t.Error(said)
	}
	os.Chmod(h.config, 0o700)
	same(t, "an undo that fails", files(t, h), after)
	if code, said := do(t, h, "", "--undo", "--yes"); code != 0 {
		t.Error(said)
	}
	same(t, "and works later", files(t, h), messy())
}

func TestUnreadableSettings(t *testing.T) {
	noRoot(t)
	h := person(t, messy())
	os.Chmod(filepath.Join(h.home, settingsPath), 0)
	if code, said := do(t, h, "", "look", "--yes"); code != 0 || there(filepath.Join(h.home, settingsPath)) {
		t.Error(said)
	}
}

type cut struct{}

// cutAt runs the program until it has moved something so many times, and ends it there as if the power had gone.
// It returns whether it was ended.
func cutAt(t *testing.T, h homes, step int, arguments ...string) (ended bool) {
	count := 0
	between = func() {
		if count++; count > step {
			panic(cut{})
		}
	}
	defer func() {
		between = func() {}
		if problem := recover(); problem != nil {
			if _, ours := problem.(cut); !ours {
				panic(problem)
			}
			ended = true
		}
	}()
	if code, said := do(t, h, "", arguments...); code != 0 {
		t.Fatal(said)
	}
	return false
}

// Wherever a reset is cut off, each file is where it was or put aside, and an undo brings all back.
func TestCutOffReset(t *testing.T) {
	for _, wished := range []string{"all", "look"} {
		for step := 0; ; step++ {
			h := person(t, messy())
			if !cutAt(t, h, step, wished, "--yes") {
				if step < 3 {
					t.Error("it was never cut off")
				}
				break
			}
			now := files(t, h)
			for name, text := range messy() {
				_, moved := h.places()[filepath.Base(name)]
				kept, _ := os.ReadFile(filepath.Join(h.aside(), h.folders()[0], filepath.Base(name)))
				if now[name] != text && (!moved || string(kept) != text) {
					t.Errorf("%s cut at %d: %s is lost", wished, step, name)
				}
			}
			if maps.Equal(now, messy()) {
				continue
			}
			if code, said := do(t, h, "", "--undo", "--yes"); code != 0 {
				t.Errorf("%s cut at %d: %s", wished, step, said)
			}
			same(t, wished+" cut off and taken back", files(t, h), messy())
		}
	}
}

// elsewhere gives the person a folder on another drive for what is put aside, and returns their files with
// those there under their usual names.
func elsewhere(t *testing.T, made map[string]string) (homes, func() map[string]string) {
	var here, there syscall.Stat_t
	other, err := os.MkdirTemp("/dev/shm", "mgem-reset")
	if err != nil {
		t.Skip("there is no other drive")
	}
	t.Cleanup(func() { os.RemoveAll(other) })
	h := person(t, nil)
	syscall.Stat(h.home, &here)
	syscall.Stat(other, &there)
	if here.Dev == there.Dev {
		t.Skip("there is no other drive")
	}
	h.state = filepath.Join(other, "mgem")
	for name, text := range made {
		path := filepath.Join(h.home, name)
		if rest, within := strings.CutPrefix(name, ".local/state/"); within {
			path = filepath.Join(other, rest)
		}
		lay(t, path, text)
	}
	return h, func() map[string]string {
		found := files(t, h)
		aside := h
		aside.home = other
		for name, text := range files(t, aside) {
			found[".local/state/"+name] = text
		}
		return found
	}
}

func TestOnAnotherDrive(t *testing.T) {
	linked := map[string]string{"dotfiles/hyprland.lua": "x", luaPath: "->../../dotfiles/hyprland.lua", settingsPath: `{"font": "x"}`}
	for _, made := range []map[string]string{messy(), linked} {
		for _, wished := range []string{"all", "look"} {
			for step := 0; ; step++ {
				h, now := elsewhere(t, made)
				ended := cutAt(t, h, step, wished, "--yes")
				if ended && maps.Equal(now(), made) {
					continue
				}
				if maps.Equal(now(), made) {
					t.Fatal("nothing was done")
				}
				if code, said := do(t, h, "", "--undo", "--yes"); code != 0 {
					t.Error(said)
				}
				same(t, wished+" on another drive", now(), made)
				if !ended {
					break
				}
			}
		}
	}
	noRoot(t)
	h, now := elsewhere(t, messy())
	os.Chmod(h.config, 0o500)
	code, said := do(t, h, "", "all", "--yes")
	os.Chmod(h.config, 0o700)
	if code == 0 || !strings.Contains(said, "nothing was changed") || len(h.folders()) > 0 {
		t.Error(said, h.folders())
	}
	same(t, "a shut folder on another drive", now(), messy())
}

// Asked for again, a reset or an undo that was cut off gets done.
func TestCutOffIsDoneByAskingAgain(t *testing.T) {
	links := map[string]string{"dotfiles/hyprland.lua": "x", ".config/mgem": "->../dotfiles", ".local/state/mgem/region": "a\n"}
	for _, made := range []map[string]string{messy(), links} {
		for step := 0; ; step++ {
			h := person(t, made)
			first := cutAt(t, h, step, "all", "--yes")
			do(t, h, "", "all", "--yes")
			if there(filepath.Join(h.home, luaPath)) {
				t.Errorf("a reset cut at %d is not done the second time", step)
			}
			h = person(t, made)
			do(t, h, "", "all", "--yes")
			second := cutAt(t, h, step, "--undo", "--yes")
			if second {
				do(t, h, "", "--undo", "--yes")
			}
			same(t, "an undo that was cut off", files(t, h), made)
			if !first && !second {
				break
			}
		}
	}
}

func TestTwoAtOnce(t *testing.T) {
	h := person(t, messy())
	unlock, err := h.lock()
	if err != nil {
		t.Fatal(err)
	}
	for _, arguments := range [][]string{{"all", "--yes"}} {
		if code, said := do(t, h, "", arguments...); code == 0 || !strings.Contains(said, "already") {
			t.Error(said)
		}
	}
	same(t, "the second", files(t, h), messy())
	unlock()
	// Many together: one after another or refused, and nothing is lost.
	done := make(chan struct{})
	for range 8 {
		go func() {
			w, _ := understand([]string{"all", "--yes"})
			h.reset(w, strings.NewReader(""), &strings.Builder{})
			done <- struct{}{}
		}()
	}
	for range 8 {
		<-done
	}
	if there(filepath.Join(h.home, luaPath)) || len(h.folders()) != 1 {
		t.Errorf("there are %q", h.folders())
	}
	do(t, h, "", "--undo", "--yes")
	same(t, "after an undo", files(t, h), messy())
}

// The folders stay in order in one second, and when the clock is set back.
func TestOrder(t *testing.T) {
	h := person(t, nil)
	os.MkdirAll(h.aside(), 0o700)
	os.Mkdir(filepath.Join(h.aside(), "zz my own"), 0o700)
	noon := time.Date(2026, 12, 31, 12, 0, 0, 0, time.UTC)
	var made []string
	for at := range 12 {
		name, err := h.newFolder(noon.Add(-time.Duration(at) * time.Hour))
		if err != nil {
			t.Fatal(err)
		}
		made = append(made, name)
	}
	slices.Reverse(made)
	if !slices.Equal(h.folders(), made) {
		t.Errorf("%q, not %q", h.folders(), made)
	}
}

// A record can have been changed by anything that the person runs. It says no more than names.
func TestRecordsOfOthers(t *testing.T) {
	h := person(t, messy())
	for _, text := range []string{
		"", "3", `{"items":[{"name":"../../../../Documents/letter"}]}`, `{"items":[{"name":"/etc/passwd","had":true}]}`,
		`{"items":[{"name":"of a later MGEM"}]}`,
	} {
		lay(t, filepath.Join(h.aside(), "2099-01-01_000000", recordName), text)
		if code, said := do(t, h, "", "--undo", "--yes"); code == 0 {
			t.Errorf("%q is taken: %s", text, said)
		}
	}
	same(t, "all is there", files(t, h), messy())
}

// While mgem-shell runs it keeps the files that it makes in step. It would not notice that one has gone.
func TestWithASession(t *testing.T) {
	h := person(t, messy())
	h.processes = t.TempDir()
	lay(t, filepath.Join(h.processes, "12", "comm"), "mgem-shell\n")
	do(t, h, "", "shortcuts", "--yes")
	want := messy()
	delete(want, keysPath)
	same(t, "with a session", files(t, h), want)
	do(t, h, "", "--undo", "--yes")
	same(t, "with a session, taken back", files(t, h), messy())
	// One with the usual settings makes none of these.
	lay(t, filepath.Join(h.processes, "12", "environ"), "A=1\x00MGEM_USUAL=/run/x\x00")
	do(t, h, "", "shortcuts", "--yes")
	delete(want, ".local/state/mgem/hyprland-keys.lua")
	same(t, "with a session of usual settings", files(t, h), want)
}

func TestList(t *testing.T) {
	h := person(t, map[string]string{settingsPath: `{"gap": 3}`, ".local/state/mgem/hyprland-keys.lua": "x"})
	read := func() (listing, map[string]bool) {
		_, text := do(t, h, "", "--list", "--json")
		var found listing
		if err := json.Unmarshal([]byte(text), &found); err != nil {
			t.Fatal(err)
		}
		own := map[string]bool{}
		for _, p := range found.Parts {
			own[p.Name] = p.Own
		}
		return found, own
	}
	found, own := read()
	want := map[string]bool{"look": false, "windows": true, "shortcuts": false, "screens": false, "bar": false, "keyboard": false, "all": true}
	if !maps.Equal(own, want) || found.Undo != nil {
		t.Errorf("%v, %v", own, found.Undo)
	}
	do(t, h, "", "windows", "--yes")
	if found, own = read(); own["windows"] || found.Undo == nil || !slices.Equal(found.Undo.Parts, []string{"windows"}) {
		t.Errorf("%v, %v", own, found.Undo)
	}
	if _, text := do(t, h, "", "--list"); !strings.Contains(text, "reset of windows") {
		t.Error(text)
	}
}

func TestHomes(t *testing.T) {
	for _, home := range []string{"", "relative", "/", "/nowhere/at/all"} {
		t.Setenv("HOME", home)
		if _, err := findHomes(); err == nil && !(home == "/" && os.Getuid() == 0) {
			t.Errorf("%q is taken", home)
		}
	}
	t.Setenv("HOME", t.TempDir())
	t.Setenv("XDG_STATE_HOME", "relative")
	if _, err := findHomes(); err == nil {
		t.Error("a relative folder is taken")
	}
}

func FuzzWithout(f *testing.F) {
	for _, text := range []string{`{"font":"a","b":[1,{"font":2}]}`, `{"a":1e999,"a":2}`, `{"\u0066ont":1}`, "{}", "[", ""} {
		f.Add(text)
	}
	f.Fuzz(func(t *testing.T, text string) {
		path := filepath.Join(t.TempDir(), "settings.json")
		os.WriteFile(path, []byte(text), 0o600)
		got, gone, err := without(path, []string{"font"})
		var before, after map[string]json.RawMessage
		if err != nil {
			if json.Unmarshal([]byte(text), &before) == nil && before != nil {
				t.Fatalf("%q is refused: %v", text, err)
			}
			return
		}
		if err := json.Unmarshal(got, &after); err != nil {
			t.Fatalf("%q becomes %q: %v", text, got, err)
		}
		json.Unmarshal([]byte(text), &before)
		_, had := before["font"]
		if _, has := after["font"]; has || had != (gone > 0) {
			t.Fatalf("%q becomes %q, %d gone", text, got, gone)
		}
		delete(before, "font")
		if len(before) != len(after) {
			t.Fatalf("%q becomes %q", text, got)
		}
	})
}
