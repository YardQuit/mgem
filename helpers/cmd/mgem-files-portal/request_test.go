// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"reflect"
	"strings"
	"testing"

	"mgem/helpers/internal/dbus"
	"mgem/helpers/internal/dbus/bustest"
	"mgem/helpers/internal/portal"
)

const app = "org.a.B"

// maker makes calls as the portal sends them, each of which has gone over a bus.
type maker struct {
	t   *testing.T
	bus *dbus.Conn
}

func newMaker(t *testing.T) *maker {
	// The system's types are not what is tested here.
	t.Setenv("XDG_DATA_DIRS", t.TempDir())
	t.Setenv("XDG_DATA_HOME", t.TempDir())
	bustest.Start(t)
	bus, err := dbus.Session()
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { bus.Close() })
	return &maker{t, bus}
}

// option is a value with its type, of JSON.
type option struct{ kind, value string }

// call is a call with a number in its handle.
func (m *maker) call(member string, number int, id string, options map[string]option) *dbus.Message {
	m.t.Helper()
	given := dbus.Dict{}
	for name, one := range options {
		decoder := json.NewDecoder(strings.NewReader("[" + one.value + "]"))
		decoder.UseNumber()
		var values []any
		if err := decoder.Decode(&values); err != nil {
			m.t.Fatal(name, err)
		}
		body, err := dbus.Arguments(one.kind, values)
		if err != nil {
			m.t.Fatal(name, err)
		}
		given[name] = body[0]
	}
	self, err := m.bus.Ask("GetId")
	if err != nil || self == "" {
		m.t.Fatal(err)
	}
	if _, err := m.bus.Call(&dbus.Message{Destination: m.name(), Path: portal.Path, Interface: interfaceName, Member: member,
		Body: []any{dbus.ObjectPath(fmt.Sprintf("/request/%d", number)), id, "", "A\ntitle", given}}); err != nil {
		m.t.Fatal(err)
	}
	for {
		got, err := m.bus.Read()
		if err != nil {
			m.t.Fatal(err)
		}
		if got.Type == dbus.MethodCall {
			return got
		}
	}
}

// name is the name that the bus has given, which a call to itself needs.
func (m *maker) name() string {
	m.t.Helper()
	const own = "org.a.Made"
	if owner, err := m.bus.Owner(own); err == nil {
		return owner
	}
	if _, err := m.bus.Request(&dbus.Message{Destination: dbus.Bus, Path: "/org/freedesktop/DBus", Interface: dbus.Bus,
		Member: "RequestName", Body: []any{own, uint32(4)}}); err != nil {
		m.t.Fatal(err)
	}
	owner, err := m.bus.Owner(own)
	if err != nil {
		m.t.Fatal(err)
	}
	return owner
}

// read is what is read of a call.
func (m *maker) read(member string, options map[string]option) *asked {
	m.t.Helper()
	a, err := read(m.call(member, 1, app, options))
	if err != nil {
		m.t.Fatal(err)
	}
	return a
}

// bytes is a path as the portal sends it.
func bytes(path string) option {
	numbers := make([]string, 0, len(path)+1)
	for _, one := range []byte(path + "\x00") {
		numbers = append(numbers, fmt.Sprint(one))
	}
	return option{"ay", "[" + strings.Join(numbers, ",") + "]"}
}

func TestWhatIsToBeChosen(t *testing.T) {
	m := newMaker(t)
	yes := option{"b", "true"}
	for _, one := range []struct {
		member  string
		options map[string]option
		want    wish
	}{
		{"OpenFile", nil, wish{Way: "open"}},
		{"OpenFile", map[string]option{"multiple": yes, "current_folder": bytes("/a b")},
			wish{Way: "open", Several: true, Folder: "/a b"}},
		{"OpenFile", map[string]option{"directory": yes}, wish{Way: "folder"}},
		{"SaveFile", map[string]option{"current_name": {"s", `"../b.txt"`}, "current_folder": bytes("/c")},
			wish{Way: "save", Name: "b.txt", Folder: "/c"}},
		{"SaveFile", map[string]option{"current_name": {"s", `"b.txt"`}, "current_file": bytes("/c/d.txt"), "multiple": yes},
			wish{Way: "save", Name: "d.txt", Folder: "/c"}},
	} {
		got := m.read(one.member, one.options).wish
		one.want.Asker, one.want.Title = app, "A title"
		one.want.Names, one.want.Types, one.want.Choices, one.want.Size = []string{}, []fileType{}, []choice{}, []int{}
		if !reflect.DeepEqual(got, one.want) {
			t.Errorf("%s %v:\n%+v, not\n%+v", one.member, one.options, got, one.want)
		}
	}
}

// What is shown is made fit for it, wherever it stands.
func TestWordsOfAProgram(t *testing.T) {
	m := newMaker(t)
	long := strings.Repeat("a", 1000)
	got := m.read("SaveFile", map[string]option{"current_file": bytes("/c/d\x1b\ne.txt"),
		"choices": {"a(ssa(ss)s)", `[["a","` + long + `",[["b","` + long + `"]],""]]`}}).wish
	if got.Name != "d e.txt" || len([]rune(got.Choices[0].Label)) != longestLabel ||
		len([]rune(got.Choices[0].Options[0])) != longestName {
		t.Errorf("got %+v", got)
	}
	a, err := read(m.call("OpenFile", 1, "org.a\u202e.B", nil))
	if err != nil || strings.Contains(a.wish.Asker, "\u202e") {
		t.Errorf("the ID: %q, %v", a.wish.Asker, err)
	}
}

func TestNamesOfFilesToSave(t *testing.T) {
	m := newMaker(t)
	// "a", "b/../c" and a name of which nothing is left.
	got := m.read("SaveFiles", map[string]option{"files": {"aay", "[[97,0],[98,47,46,46,47,99,0],[27,0]]"}}).wish
	if got.Way != "into" || !reflect.DeepEqual(got.Names, []string{"a", "c", "file"}) {
		t.Errorf("got %+v", got)
	}
	many := "[" + strings.Repeat("[97,0],", mostNames) + "[97,0]]"
	for _, files := range []string{"[]", many} {
		if _, err := read(m.call("SaveFiles", 1, app, map[string]option{"files": {"aay", files}})); err == nil {
			t.Errorf("%d bytes of names were taken", len(files))
		}
	}
	if _, err := read(m.call("SaveFiles", 1, app, nil)); err == nil {
		t.Error("no names were taken")
	}
}

func TestTypes(t *testing.T) {
	m := newMaker(t)
	two := `[["One",[[0,"*.a"],[1,"image/png"]]],["T\u202ewo\n",[[0,"*.b"]]]]`
	a := m.read("OpenFile", map[string]option{"filters": {"a(sa(us))", two}, "current_filter": {"(sa(us))", `["T\u202ewo\n",[[0,"*.b"]]]`}})
	want := []fileType{{"One", []string{"*.a"}, []string{"image/png"}}, {"Two", []string{"*.b"}, []string{}}}
	if a.wish.Type != 1 || !reflect.DeepEqual(a.wish.Types, want) {
		t.Errorf("got %d of %+v", a.wish.Type, a.wish.Types)
	}
	a = m.read("SaveFile", map[string]option{"current_filter": {"(sa(us))", `["One",[[0,"*.a"]]]`}})
	if a.wish.Type != 0 || len(a.wish.Types) != 1 {
		t.Errorf("one alone: %d of %+v", a.wish.Type, a.wish.Types)
	}
	// What is too much is left out, and the rest stays.
	patterns := strings.Repeat(`[0,"*.a"],`, mostPatterns+10) + `[0,"*.b"]`
	long := `["Long",[[0,"` + strings.Repeat("*", 5000) + `"],[0,"` + strings.Repeat("*", longestPattern+1) + `"],[0,"*.c"]]]`
	many := strings.Repeat(`["More",[[0,"*.a"]]],`, mostTypes) + `["Last",[[0,"*.a"]]]`
	a = m.read("OpenFile", map[string]option{"filters": {"a(sa(us))", `[["Many",[` + patterns + `]],` + long + "," + many + "]"}})
	types := a.wish.Types
	if len(types) != mostTypes || len(types[0].Patterns) != mostPatterns || len(types[1].Patterns) != 0 {
		t.Errorf("%d types, the first with %d patterns, the second with %d", len(types), len(types[0].Patterns), len(types[1].Patterns))
	}
	if a = m.read("OpenFile", map[string]option{"filters": {"a(sa(us))", "[" + long + "]"}}); !reflect.DeepEqual(a.wish.Types[0].Patterns, []string{"*.c"}) {
		t.Errorf("long patterns: %q", a.wish.Types[0].Patterns)
	}
}

func TestChoices(t *testing.T) {
	m := newMaker(t)
	read := func(text string) (*asked, error) {
		return read(m.call("OpenFile", 1, app, map[string]option{"choices": {"a(ssa(ss)s)", text}}))
	}
	a, err := read(`[["yes","Yes?",[],"true"],["no","No?",[],""],["of","Of",[["x","X"],["y","Y\n"]],"y"],["odd","Odd",[["x","X"]],"z"]]`)
	want := []choice{{"Yes?", []string{}, 1}, {"No?", []string{}, 0}, {"Of", []string{"X", "Y"}, 1}, {"Odd", []string{"X"}, 0}}
	if err != nil || !reflect.DeepEqual(a.wish.Choices, want) {
		t.Errorf("got %+v, %v", a, err)
	}
	one := `["a","A",[],""]`
	if _, err := read("[" + strings.Repeat(one+",", mostChoices) + one + "]"); err == nil {
		t.Error("too many were taken")
	}
	if _, err := read(`[["a","A",[` + strings.Repeat(`["x","X"],`, mostOptions) + `["x","X"]],""]]`); err == nil {
		t.Error("one of too many was taken")
	}
}

// resulted is a result as JSON, after it has gone over the bus.
func resulted(t *testing.T, a *asked, given answer) string {
	t.Helper()
	result, err := a.result(given)
	if err != nil {
		return err.Error()
	}
	var plain []string
	for _, name := range []string{"uris", "writable", "current_filter", "choices"} {
		if result[name] != nil {
			plain = append(plain, fmt.Sprintf("%s %v", name, result[name]))
		}
	}
	return strings.Join(plain, ", ")
}

func TestResults(t *testing.T) {
	m := newMaker(t)
	open := m.read("OpenFile", nil)
	several := m.read("OpenFile", map[string]option{"multiple": {"b", "true"}})
	save := m.read("SaveFile", nil)
	refused := errAnswer.Error()
	for _, one := range []struct {
		asked *asked
		uris  []string
		want  string
	}{
		{open, []string{"file:///a%20b"}, "uris [file:///a%20b], writable true"},
		{open, []string{"file:///a%FFb"}, "uris [file:///a%FFb], writable true"},
		{open, []string{"file:///a/../b"}, "uris [file:///b], writable true"},
		{open, []string{"file:///a", "file:///b"}, refused},
		{several, []string{"file:///a", "file:///b"}, "uris [file:///a file:///b], writable true"},
		{several, []string{"file:///a", "sftp://b/c"}, refused},
		{save, []string{"file:///a"}, "uris [file:///a]"},
		{save, nil, refused}, {save, []string{"file://host/a"}, refused}, {save, []string{"/a"}, refused},
		{save, []string{"file:///a?b"}, refused}, {save, []string{"file:///a#b"}, refused},
		{save, []string{"file:///a%00b"}, refused}, {save, []string{"file:a"}, refused}, {save, []string{""}, refused},
	} {
		given := answer{End: "chosen", URIs: one.uris, Reals: one.uris, Type: -1}
		if got := resulted(t, one.asked, given); got != one.want {
			t.Errorf("%q: %q, not %q", one.uris, got, one.want)
		}
	}
	one := []string{"file:///a"}
	if _, err := open.result(answer{End: "other", URIs: one, Reals: one, Type: -1}); err == nil {
		t.Error("an end that there is not was taken")
	}
}

// A program knows its types and choices by what it has sent, not by what was shown.
func TestTypesAndChoicesInAResult(t *testing.T) {
	m := newMaker(t)
	a := m.read("SaveFile", map[string]option{"filters": {"a(sa(us))", `[["O\nne",[[0,"*.a"]]],["Two",[[1,"b/c"]]]]`},
		"choices": {"a(ssa(ss)s)", `[["yes","Yes?",[],"true"],["of","Of",[["x","X"],["y","Y"]],"y"]]`}})
	given := answer{End: "chosen", URIs: []string{"file:///a"}, Reals: []string{"file:///a"}, Type: 0,
		Chosen: []int{0, 1}}
	result, err := a.result(given)
	if err != nil {
		t.Fatal(err)
	}
	wanted := func(kind, text string) any {
		decoder := json.NewDecoder(strings.NewReader("[" + text + "]"))
		decoder.UseNumber()
		var values []any
		if err := decoder.Decode(&values); err != nil {
			t.Fatal(err)
		}
		body, err := dbus.Arguments(kind, values)
		if err != nil {
			t.Fatal(err)
		}
		return body[0]
	}
	if want := wanted("(sa(us))", `["O\nne",[[0,"*.a"]]]`); !reflect.DeepEqual(result["current_filter"], want) {
		t.Errorf("the type: %v, not %v", result["current_filter"], want)
	}
	if want := wanted("a(ss)", `[["yes","false"],["of","y"]]`); !reflect.DeepEqual(result["choices"], want) {
		t.Errorf("the choices: %v, not %v", result["choices"], want)
	}
	for _, bad := range []answer{{Type: 2, Chosen: []int{0, 0}}, {Chosen: []int{0}}, {Chosen: []int{0, 2}}, {Chosen: []int{-1, 0}}} {
		bad.End, bad.URIs, bad.Reals = given.End, given.URIs, given.Reals
		if _, err := a.result(bad); err == nil {
			t.Errorf("%+v was taken", bad)
		}
	}
}

// What the person was told is what a program gets, whatever was turned since.
func TestWhatIsGivenOfLinks(t *testing.T) {
	folder, err := filepath.EvalSymlinks(t.TempDir())
	if err != nil {
		t.Fatal(err)
	}
	t.Chdir(folder)
	for _, name := range []string{"real", "other"} {
		if err := os.Mkdir(name, 0o700); err != nil {
			t.Fatal(err)
		}
		if err := os.WriteFile(filepath.Join(name, "file"), nil, 0o600); err != nil {
			t.Fatal(err)
		}
	}
	for name, to := range map[string]string{"link": "real/file", "way": "real", "lost": "real/nothing", "two": "link"} {
		if err := os.Symlink(to, name); err != nil {
			t.Fatal(err)
		}
	}
	for _, one := range []struct{ path, real, want string }{
		{"real/file", "real/file", "real/file"},
		{"link", "real/file", "real/file"}, {"two", "real/file", "real/file"}, {"way", "real", "real"},
		// What was told holds, and not where the link leads now.
		{"link", "other/file", "other/file"},
		{"way/file", "real/file", "way/file"}, {"way/file", "other/file", ""},
		{"real/new", "real/new", "real/new"}, {"lost", "real/nothing", "real/nothing"},
		{"real/file", "other/file", ""}, {"link", "link", ""}, {"link", "way/file", ""}, {"link", "gone/file", ""},
	} {
		want := one.want
		if want != "" {
			want = filepath.Join(folder, want)
		}
		if got := meant(filepath.Join(folder, one.path), filepath.Join(folder, one.real)); got != want {
			t.Errorf("%s that led to %s: %q, not %q", one.path, one.real, got, want)
		}
	}
	m := newMaker(t)
	open := m.read("OpenFile", nil)
	uri := func(name string) []string { return []string{"file://" + folder + "/" + name} }
	for _, one := range []struct {
		reals []string
		want  error
	}{{uri("real/file"), nil}, {uri("link"), errTurned}, {nil, errAnswer}, {[]string{""}, errAnswer}} {
		if _, err := open.result(answer{End: "chosen", URIs: uri("link"), Reals: one.reals, Type: -1}); err != one.want {
			t.Errorf("%q: %v, not %v", one.reals, err, one.want)
		}
	}
}

func TestNamesThatAreFree(t *testing.T) {
	folder := t.TempDir()
	for _, name := range []string{"a.pdf", "a (2).pdf", ".b"} {
		if err := os.WriteFile(filepath.Join(folder, name), nil, 0o600); err != nil {
			t.Fatal(err)
		}
	}
	// A link that leads nowhere would be written through.
	if err := os.Symlink("nowhere", filepath.Join(folder, "link")); err != nil {
		t.Fatal(err)
	}
	long := strings.Repeat("å", 125) + ".tar"
	if err := os.WriteFile(filepath.Join(folder, long), nil, 0o600); err != nil {
		t.Fatal(err)
	}
	if got := free(folder, []string{long}); os.WriteFile(got[0], nil, 0o600) != nil || !strings.HasSuffix(got[0], "å (2).tar") {
		t.Errorf("a long name: %q", got)
	}
	got := free(folder, []string{"a.pdf", "a.pdf", "new", ".b", "link", "new"})
	want := []string{"a (3).pdf", "a (4).pdf", "new", ".b (2)", "link (2)", "new (2)"}
	for i := range want {
		if want[i] = filepath.Join(folder, want[i]); got[i] != want[i] {
			t.Errorf("%s, not %s", got[i], want[i])
		}
	}
}

func TestKinds(t *testing.T) {
	folder := t.TempDir()
	for name, text := range map[string]string{
		"aliases":    "image/x-a image/a\n",
		"subclasses": "image/b image/a\nimage/c image/b\nimage/a image/c\napplication/x-script text/plain\n",
	} {
		if err := os.WriteFile(filepath.Join(folder, name), []byte(text), 0o600); err != nil {
			t.Fatal(err)
		}
	}
	k := readKinds([]string{"/nowhere", folder})
	for given, want := range map[string]string{
		"image/A": "image/a image/b image/c", "image/x-a": "image/a image/b image/c", "image/*": "image/*", "x/y": "x/y",
		"text/plain": "text/plain text/* application/x-script", "application/octet-stream": "*/*",
	} {
		if got := strings.Join(k.of(given), " "); got != want {
			t.Errorf("%s: %s, not %s", given, got, want)
		}
	}
}
