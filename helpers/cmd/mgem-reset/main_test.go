// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"encoding/json"
	"fmt"
	"io/fs"
	"maps"
	"math/rand"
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
	for _, name := range []string{"XDG_CONFIG_HOME", "XDG_STATE_HOME", "XDG_DATA_HOME", "HYPRLAND_INSTANCE_SIGNATURE"} {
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

// The refresh rate of a screen and the one on battery are in the same file as its place.
func TestWhatAPartHas(t *testing.T) {
	const screens = `{"DP-1": {"vrr": "always", "battery": 60}}`
	h := person(t, map[string]string{settingsPath: `{"barParts": ["clock"], "promptLines": 1, "prompt": false}`,
		".config/mgem/screens.json": screens})
	for _, step := range []struct{ part, settings string }{
		{"screens", `{"barParts": ["clock"], "promptLines": 1, "prompt": false}`},
		{"look", "{\n    \"barParts\": [\n        \"clock\"\n    ]\n}\n"},
		{"bar", "{}\n"},
	} {
		do(t, h, "", step.part, "--yes")
		same(t, step.part, files(t, h), map[string]string{settingsPath: step.settings})
	}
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

// Wherever an undo is cut off, or the undo after it, what was there before the reset and what was set since can both
// be had back by the same command.
func TestCutOffUndoHidesNothing(t *testing.T) {
	link := map[string]string{"dotfiles/hyprland.lua": "x", ".config/mgem": "->../dotfiles"}
	plain := map[string]string{settingsPath: `{"font":"old"}`, luaPath: "old", keysPath: "old"}
	later := map[string]string{settingsPath: "later", luaPath: "later"}
	for name, made := range map[string]map[string]string{"files": plain, "a link": link} {
		for _, elsewhereToo := range []bool{false, true} {
			for _, undos := range []int{0, 1, 2} {
				for step, ended := 0, true; ended; step++ {
					h, now := person(t, made), func() map[string]string { return nil }
					now = func() map[string]string { return files(t, h) }
					if elsewhereToo {
						h, now = elsewhere(t, made)
					}
					do(t, h, "", "all", "--yes")
					for path, text := range later {
						lay(t, filepath.Join(h.home, path), text)
					}
					newer := now()
					for range undos {
						do(t, h, "", "--undo", "--yes")
					}
					ended = cutAt(t, h, step, "--undo", "--yes")
					where := fmt.Sprintf("%s, elsewhere %v, after %d undos, cut at %d", name, elsewhereToo, undos, step)
					if _, listed := do(t, h, "", "--list"); ended && !strings.Contains(listed, "was cut off") {
						t.Errorf("%s: not told of: %s", where, listed)
					}
					sawOld, sawNew := false, false
					for range 3 {
						if code, said := do(t, h, "", "--undo", "--yes"); code != 0 {
							t.Fatalf("%s: %s", where, said)
						}
						sawOld, sawNew = sawOld || maps.Equal(now(), made), sawNew || maps.Equal(now(), newer)
					}
					if !sawOld || !sawNew {
						t.Errorf("%s: before the reset %v, since then %v, now %q", where, sawOld, sawNew, now())
					}
				}
			}
		}
	}
}

// Taking back what was cut off can be cut off too.
func TestCutOffWhileMending(t *testing.T) {
	for _, made := range []map[string]string{messy(), {"dotfiles/hyprland.lua": "x", ".config/mgem": "->../dotfiles"}} {
		for first, ended := 0, true; ended; first++ {
			for second, again := 0, true; again; second++ {
				h := person(t, made)
				do(t, h, "", "all", "--yes")
				ended = cutAt(t, h, first, "--undo", "--yes")
				again = ended && cutAt(t, h, second, "--undo", "--yes")
				if again {
					do(t, h, "", "--undo", "--yes")
				}
				same(t, fmt.Sprintf("cut at %d and %d", first, second), files(t, h), made)
			}
		}
	}
}

// What was changed after a cut is not lost by taking back the run that was cut off.
func TestChangedSinceTheCut(t *testing.T) {
	for step, ended := 0, true; ended; step++ {
		h := person(t, messy())
		ended = cutAt(t, h, step, "all", "--yes")
		lay(t, filepath.Join(h.home, luaPath), "since")
		if !ended {
			break
		}
		do(t, h, "", "--undo", "--yes")
		found := false
		filepath.WalkDir(h.home, func(path string, _ fs.DirEntry, _ error) error {
			text, _ := os.ReadFile(path)
			found = found || string(text) == "since"
			return nil
		})
		if !found {
			t.Errorf("cut at %d: what was written since is lost", step)
		}
		if now := files(t, h); now[settingsPath] != messy()[settingsPath] {
			t.Errorf("cut at %d: the settings are not back: %q", step, now)
		}
	}
}

// Only a change of one's own file for Hyprland has it read its files again, and it does not matter if that fails.
func TestHyprlandFollows(t *testing.T) {
	for _, ends := range []string{"0", "4"} {
		h := person(t, messy())
		tools := t.TempDir()
		lay(t, filepath.Join(tools, "hyprctl"), "#!/bin/sh\necho \"$@\" >> \"$HOME/told\"\nexit "+ends+"\n")
		os.Chmod(filepath.Join(tools, "hyprctl"), 0o755)
		t.Setenv("PATH", tools+":"+os.Getenv("PATH"))
		t.Setenv("HYPRLAND_INSTANCE_SIGNATURE", "gone")
		told := func() string {
			text, _ := os.ReadFile(filepath.Join(h.home, "told"))
			return string(text)
		}
		do(t, h, "", "--list")
		do(t, h, "", "look", "--yes")
		if told() != "" {
			t.Errorf("Hyprland was told %q for nothing", told())
		}
		if code, said := do(t, h, "", "all", "--yes"); code != 0 || told() != "reload\n" {
			t.Errorf("%d, Hyprland was told %q: %s", code, told(), said)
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

// A folder of a run that nothing sensible is known of does not shut the way back, and nothing in it is touched.
func TestCutOffOfOthers(t *testing.T) {
	for _, text := range []string{
		"{}", "null", "", `{"items":[{"name":".."}]}`, `{"doing":"reset","items":[{"name":"settings.json"},{"name":"other"}]}`,
	} {
		h := person(t, messy())
		folder := filepath.Join(h.aside(), "2099-01-01_000000")
		lay(t, filepath.Join(folder, recordName), text)
		lay(t, filepath.Join(folder, comingName, "settings.json"), "of others")
		if code, said := do(t, h, "", "all", "--yes"); code != 0 {
			t.Errorf("%q stops a reset: %s", text, said)
		}
		if code, said := do(t, h, "", "--undo", "--yes"); code != 0 {
			t.Errorf("%q stops an undo: %s", text, said)
		}
		same(t, text, files(t, h), messy())
		if left, _ := os.ReadFile(filepath.Join(folder, comingName, "settings.json")); string(left) != "of others" {
			t.Errorf("%q: what is in the folder has changed", text)
		}
	}
}

// What is to come is in a folder of the run, and not where a link leads.
func TestComingIsALink(t *testing.T) {
	h := person(t, messy())
	folder := filepath.Join(h.aside(), "2099-01-01_000000")
	lay(t, filepath.Join(h.home, "Documents", "settings.json"), "of a program")
	lay(t, filepath.Join(folder, recordName), `{"doing":"reset","items":[{"name":"settings.json","had":true}]}`)
	lay(t, filepath.Join(folder, comingName), "->"+filepath.Join(h.home, "Documents"))
	want := files(t, h)
	do(t, h, "", "--undo", "--yes")
	do(t, h, "", "look", "--yes")
	do(t, h, "", "--undo", "--yes")
	same(t, "with a link", files(t, h), want)
}

// namesIn returns the names of what is in a folder.
func namesIn(folder string) (names []string) {
	entries, _ := os.ReadDir(folder)
	for _, entry := range entries {
		names = append(names, entry.Name())
	}
	return names
}

// powerCut does what a power cut can do where the drive of what is put aside is behind the other one: a copy from there
// has its first name again, if its name is not in settled, which has those that are on the disk for each folder.
// It returns the items of which nothing else is left.
func powerCut(t *testing.T, h homes, settled map[string][]string) (only []string) {
	t.Helper()
	for _, run := range h.folders() {
		folder := filepath.Join(h.aside(), run)
		for name, p := range h.places() {
			kept := filepath.Join(folder, name)
			// What MGEM makes itself is on the same drive, which keeps the order.
			if !there(kept) || strings.HasPrefix(p.path, h.state) || slices.Contains(settled[folder], name) {
				continue
			}
			if err := os.Rename(kept, partOf(kept)); err != nil {
				t.Fatal(err)
			}
			if there(p.path) {
				continue
			}
			only = append(only, name)
		}
	}
	return only
}

// contents returns every text that a file has, and whether one of them is where the person can have it back from: not
// under the name of a copy that is not whole, nor among what is to come.
func contents(h homes) map[string]bool {
	found := map[string]bool{}
	for _, root := range []string{h.home, h.state} {
		filepath.WalkDir(root, func(path string, entry fs.DirEntry, err error) error {
			if err == nil && entry.Type().IsRegular() {
				text, _ := os.ReadFile(path)
				hidden := strings.Contains(path, partMark) || strings.Contains(path, comingName)
				found[string(text)] = found[string(text)] || !hidden
			}
			return nil
		})
	}
	return found
}

// Whatever is gone from its place is on the other drive by its own name. If that drive has not kept its word, the copy
// has its first name yet, and is kept.
func TestPowerCutOnTwoDrives(t *testing.T) {
	defer func(was func(*os.File) error) { flush = was }(flush)
	link := map[string]string{settingsPath: "->../../dotfiles/settings.json", luaPath: "x", "dotfiles/settings.json": "{}"}
	for _, made := range []map[string]string{messy(), link} {
		for _, wished := range []string{"all", "--undo"} {
			for _, honest := range []bool{true, false} {
				for step := 0; ; step++ {
					flush = func(*os.File) error { return nil }
					h, now := elsewhere(t, made)
					if wished == "--undo" {
						do(t, h, "", "all", "--yes")
						lay(t, filepath.Join(h.home, settingsPath), "since")
						lay(t, filepath.Join(h.home, luaPath), "since")
					}
					before, had, runs, settled := now(), contents(h), h.folders(), map[string][]string{}
					for _, run := range runs {
						settled[filepath.Join(h.aside(), run)] = namesIn(filepath.Join(h.aside(), run))
					}
					if honest {
						flush = func(open *os.File) error { settled[open.Name()] = namesIn(open.Name()); return nil }
					}
					if !cutAt(t, h, step, wished, "--yes") {
						break
					}
					where := fmt.Sprintf("%s, honest %v, cut at %d", wished, honest, step)
					only := powerCut(t, h, settled)
					if _, err := h.mend(); honest && err != nil || !honest && len(only) > 0 && err == nil {
						t.Errorf("%s: %v, only a copy of %v", where, err, only)
					}
					if honest {
						same(t, where, now(), before)
					}
					for text := range had {
						if !contents(h)[text] {
							t.Errorf("%s: %.40q is lost", where, text)
						}
					}
				}
			}
		}
	}
}

// A copy that is like nothing else is kept and told of, wherever it lies, and whatever is in its place stays there.
func TestOnlyACopy(t *testing.T) {
	for size, text := range map[string]string{"small": "mine", "large": strings.Repeat("mine", 2<<20), "folder": "mine"} {
		for _, beside := range []string{"what is put aside", "the place"} {
			for _, replaced := range []bool{false, true} {
				h, _ := elsewhere(t, nil)
				where := fmt.Sprintf("%s, beside %s, replaced %v", size, beside, replaced)
				folder, name, inside := filepath.Join(h.aside(), "2099-01-01_000000"), "settings.json", ""
				if size == "folder" {
					name, inside = configFolder, "settings.json"
				}
				place := h.places()[name].path
				lay(t, filepath.Join(folder, recordName), fmt.Sprintf(`{"doing":"reset","items":[{"name":%q,"had":true}]}`, name))
				os.Mkdir(filepath.Join(folder, comingName), 0o700)
				os.MkdirAll(filepath.Dir(place), 0o755)
				lay(t, filepath.Join(map[string]string{"the place": partOf(place), "what is put aside": partOf(filepath.Join(folder, name))}[beside],
					inside), text)
				if replaced {
					lay(t, filepath.Join(place, inside), "new")
				}
				code, said := do(t, h, "", "--undo", "--yes")
				kept := filepath.Join(folder, "copy-1-"+name)
				if code == 0 || strings.Contains(said, "is taken back") || !strings.Contains(said, h.shown(kept)) {
					t.Errorf("%s: %d, %s", where, code, said)
				}
				do(t, h, "", "--undo", "--yes")
				if got, _ := os.ReadFile(filepath.Join(kept, inside)); string(got) != text {
					t.Errorf("%s: the copy is lost", where)
				}
				if got, _ := os.ReadFile(filepath.Join(place, inside)); replaced && string(got) != "new" {
					t.Errorf("%s: now %.20q is in the place", where, got)
				}
			}
		}
	}
}

// A copy that was being deleted, as all of it is in the place again, is not taken for the only one.
func TestCopyHalfDeleted(t *testing.T) {
	h, _ := elsewhere(t, map[string]string{settingsPath: "whole", luaPath: "whole too"})
	folder, earlier := filepath.Join(h.aside(), "2099-01-01_000000"), filepath.Join(h.aside(), "2098-01-01_000000")
	lay(t, filepath.Join(folder, recordName),
		`{"doing":"undo","of":"2098-01-01_000000","items":[{"name":"mgem","had":true,"came":"folder"}]}`)
	os.Mkdir(filepath.Join(folder, comingName), 0o700)
	lay(t, filepath.Join(partOf(filepath.Join(folder, configFolder)), "settings.json"), "whole")
	lay(t, filepath.Join(earlier, recordName), `{"doing":"reset","items":[{"name":"mgem","had":true}]}`)
	lay(t, filepath.Join(earlier, configFolder, "settings.json"), "earlier")
	if taken, err := h.mend(); !taken || err != nil {
		t.Error(taken, err)
	}
	same(t, "as before", files(t, h), map[string]string{settingsPath: "whole", luaPath: "whole too"})
	if left := contents(h); !left["earlier"] || there(folder) {
		t.Error("left over:", left)
	}
}

// Beside a place a copy can lie of which no run is known. A reset goes on, keeps it and says where.
func TestCopyOfNoRun(t *testing.T) {
	h := person(t, messy())
	lay(t, partOf(filepath.Join(h.home, settingsPath)), "mine")
	code, said := do(t, h, "", "look", "--yes")
	if code != 0 || !strings.Contains(said, "copy-1-settings.json") || !contents(h)["mine"] {
		t.Error(code, said)
	}
}

// A copy that a run has moved before it failed is told of by the error, and by --list for as long as it is there.
func TestCopyOfAFailedRun(t *testing.T) {
	defer func(was func(*os.File) error) { flush = was }(flush)
	found := 0
	for step := range 12 {
		flush = func(*os.File) error { return nil }
		h, _ := elsewhere(t, messy())
		lay(t, partOf(filepath.Join(h.home, settingsPath)), "mine")
		count := 0
		flush = func(*os.File) error {
			if count++; count == step+1 {
				return syscall.EIO
			}
			return nil
		}
		code, said := do(t, h, "", "look", "--yes")
		_, listed := do(t, h, "", "--list")
		for _, run := range h.folders() {
			for _, path := range h.copies(run) {
				if code != 0 {
					found++
				}
				if !strings.Contains(said, path) || !strings.Contains(listed, path) {
					t.Errorf("%d, flush %d: %s is not told of: %s\n%s", code, step, path, said, listed)
				}
			}
		}
	}
	if found == 0 {
		t.Error("no run has failed after it")
	}
}

// Folders that nobody may write to do not stay in the way on two drives, and what a link leads to keeps its rights.
func TestFoldersWithoutTheRightToWrite(t *testing.T) {
	noRoot(t)
	made := map[string]string{"dotfiles/hyprland.lua": "x", ".config/mgem": "->../dotfiles"}
	h, now := elsewhere(t, made)
	do(t, h, "", "all", "--yes")
	other := filepath.Join(h.home, "Documents")
	lay(t, filepath.Join(other, "letter"), "dear")
	lay(t, filepath.Join(h.config, "own", "notes", "file"), "mine")
	os.Symlink(other, filepath.Join(h.config, "own", "link"))
	for _, folder := range []string{other, filepath.Join(h.config, "own", "notes"), filepath.Join(h.config, "own")} {
		os.Chmod(folder, 0o500)
	}
	defer os.Chmod(other, 0o700)
	since := now()
	for round := range 6 {
		if code, said := do(t, h, "", "--undo", "--yes"); code != 0 {
			t.Fatal(round, said)
		}
		if round%2 == 1 {
			same(t, "there again", now(), since)
			if facts, err := os.Stat(filepath.Join(h.config, "own")); err != nil || facts.Mode().Perm() != 0o500 {
				t.Error("the rights have changed", facts, err)
			}
		}
	}
	if facts, _ := os.Stat(other); facts.Mode().Perm() != 0o500 {
		t.Error("the rights of what a link leads to have changed")
	}
	filepath.WalkDir(filepath.Dir(h.config), func(path string, entry fs.DirEntry, _ error) error {
		if strings.HasPrefix(entry.Name(), partMark) {
			t.Error(path, "is left")
		}
		if entry.IsDir() {
			os.Chmod(path, 0o700)
		}
		return nil
	})
	filepath.WalkDir(h.state, func(path string, entry fs.DirEntry, _ error) error {
		if entry.IsDir() {
			os.Chmod(path, 0o700)
		}
		return nil
	})
}

// The start of a large file that is whole in its place is no copy to tell of.
func TestLargeFileCutShort(t *testing.T) {
	large := strings.Repeat("0123456789", 1<<19)
	h, _ := elsewhere(t, map[string]string{settingsPath: large})
	folder := filepath.Join(h.aside(), "2099-01-01_000000")
	lay(t, filepath.Join(folder, recordName), `{"doing":"reset","items":[{"name":"settings.json","had":true}]}`)
	os.Mkdir(filepath.Join(folder, comingName), 0o700)
	lay(t, partOf(filepath.Join(folder, "settings.json")), large[:len(large)-7])
	if taken, err := h.mend(); !taken || err != nil || there(folder) {
		t.Error(taken, err)
	}
	same(t, "in its place", files(t, h), map[string]string{settingsPath: large})
}

// Whatever a person does, and wherever it is cut off, also by a drive that loses a name, each thing they had is there
// after the next command, and what is under a name of a copy is told of.
func TestRandomRuns(t *testing.T) {
	for seed := range int64(400) {
		random := rand.New(rand.NewSource(seed))
		h, count, done := person(t, nil), 0, []string{}
		if seed%2 == 0 {
			h, _ = elsewhere(t, nil)
		}
		write := func() {
			count++
			text := fmt.Sprintf(`{"font": "mine %d"}`, count)
			if random.Intn(60) == 0 {
				text += strings.Repeat(" ", maxFile)
			}
			place := h.places()[[]string{"settings.json", "hyprland.lua", "screens.json", "green.json"}[random.Intn(4)]].path
			os.MkdirAll(filepath.Dir(place), 0o755)
			os.WriteFile(place, []byte(text), 0o644)
		}
		for range 12 {
			act := random.Intn(10)
			if act < 3 {
				write()
				done = append(done, "write")
				continue
			}
			if act == 3 && isFolder(h.config) {
				count++
				store := filepath.Join(h.home, fmt.Sprintf("dotfiles%d", count))
				os.Rename(h.config, store)
				os.Symlink(store, h.config)
				done = append(done, "link")
				continue
			}
			before := contents(h)
			wished := []string{"all", "look", "screens", "--undo", "--undo", "--undo"}[random.Intn(6)]
			step := random.Intn(60)
			ended, said := false, ""
			func() {
				at := 0
				between = func() {
					if at++; at > step {
						panic(cut{})
					}
				}
				defer func() {
					between = func() {}
					if problem := recover(); problem != nil {
						ended = problem == any(cut{})
						if !ended {
							panic(problem)
						}
					}
				}()
				_, said = do(t, h, "", wished, "--yes")
			}()
			done = append(done, fmt.Sprintf("%s cut %v", wished, ended))
			if one, some := h.cutOff(); some && ended && seed%2 == 0 && random.Intn(2) == 0 {
				// The name of a copy that has gone to the other drive is lost.
				name := one.Items[random.Intn(len(one.Items))].Name
				path := h.places()[name].path
				lose := []string{path, filepath.Join(h.aside(), one.name, name)}[random.Intn(2)]
				if !strings.HasPrefix(path, h.state) && there(lose) && !there(partOf(lose)) {
					os.Rename(lose, partOf(lose))
					done = append(done, "lost "+lose)
				}
			}
			after := contents(h)
			// A command that refuses, as with a link that it does not touch, leaves that to the next.
			_, waits := h.cutOff()
			for text := range before {
				named, some := after[text]
				if strings.Contains(text, "mine") && (!some || !waits && !named) {
					t.Fatalf("seed %d: %.24q is lost after\n%s\n%s", seed, text, strings.Join(done, "\n"), said)
				}
			}
			for _, run := range h.folders() {
				for _, path := range h.copies(run) {
					if !waits && !slices.Contains(done, path) {
						if done = append(done, path); !strings.Contains(said, path) {
							t.Fatalf("seed %d: %s is not told of after\n%s\n%s", seed, path, strings.Join(done, "\n"), said)
						}
					}
				}
			}
		}
	}
}

// A step that fails with an error, at any time, leaves all as it was, also when what comes is in its place already.
func TestFailingStepOnTwoDrives(t *testing.T) {
	noRoot(t)
	defer func(was func(*os.File) error) { flush, between = was, func() {} }(flush)
	for _, wished := range []string{"all", "look", "--undo"} {
		for _, fault := range []string{"write", "delete"} {
			failed := false
			for step := 0; ; step++ {
				h, now := elsewhere(t, messy())
				if wished == "--undo" {
					do(t, h, "", "all", "--yes")
					lay(t, filepath.Join(h.home, settingsPath), "since")
				}
				before, runs, count, shut := now(), len(h.folders()), 0, ""
				if fault == "write" {
					flush = func(*os.File) error {
						if count++; count == step+1 {
							return syscall.EIO
						}
						return nil
					}
				} else {
					// What has come cannot be deleted from where it waited.
					between = func() {
						if count++; count == step+1 && len(h.folders()) > runs {
							shut = filepath.Join(h.aside(), h.folders()[0], comingName)
							os.Chmod(shut, 0o500)
						}
					}
				}
				code, said := do(t, h, "", wished, "--yes")
				flush, between = func(*os.File) error { return nil }, func() {}
				if shut != "" {
					os.Chmod(shut, 0o700)
				}
				if count <= step {
					break
				}
				if code != 0 {
					failed = true
					if strings.Contains(said, "Not all of it") {
						if _, err := h.mend(); err != nil {
							t.Error(err)
						}
					}
					same(t, fmt.Sprintf("%s, %s fails at %d: %s", wished, fault, step, said), now(), before)
				}
			}
			// Nothing comes in a reset of all.
			if !failed && (wished != "all" || fault != "delete") {
				t.Errorf("%s: no %s has failed", wished, fault)
			}
		}
	}
}

// Where an undo has taken things from is such a name as well.
func TestCutOffRecordsOfOthers(t *testing.T) {
	for _, of := range []string{"../../../../..", "/etc", "..", "", "2099-01-01_000000", "2098-01-01_000000"} {
		h := person(t, messy())
		folder := filepath.Join(h.aside(), "2099-01-01_000000")
		for _, item := range []string{"config", "../../../../../Documents/letter", "settings.json"} {
			text := fmt.Sprintf(`{"doing":"undo","of":%q,"items":[{"name":%q,"had":true,"came":"folder"}]}`, of, item)
			lay(t, filepath.Join(folder, recordName), text)
			lay(t, filepath.Join(folder, comingName, "letter"), "of the record")
			do(t, h, "", "--undo", "--yes")
			do(t, h, "", "look", "--yes")
			do(t, h, "", "--undo", "--yes")
			if got := files(t, h)["Documents/letter"]; got != "dear" {
				t.Errorf("of %q, %q: the letter is now %q", of, item, got)
			}
			if got := files(t, h)[settingsPath]; got != messy()[settingsPath] {
				t.Errorf("of %q, %q: the settings are now %q", of, item, got)
			}
		}
	}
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
	want := map[string]bool{"look": false, "windows": true, "depth": false, "shortcuts": false, "screens": false, "bar": false, "keyboard": false, "all": true}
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
