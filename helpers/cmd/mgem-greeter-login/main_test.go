// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"context"
	"encoding/binary"
	"encoding/json"
	"errors"
	"io"
	"net"
	"os"
	"os/exec"
	"path/filepath"
	"reflect"
	"slices"
	"strings"
	"syscall"
	"testing"
	"time"

	"mgem/helpers/internal/face"
)

const step = 200 * time.Millisecond

// served is a made-up greetd. It answers each request by turn and keeps what it was asked.
type served struct {
	path  string
	asked chan map[string]any
}

// slowly before an answer has greetd take its time with it, as PAM does. If the other end has hung up by then, that counts
// as something it was asked.
const slowly, slowTime = "slowly ", 5 * step / 2

// serve has greetd answer with these lines. After "hang up" it closes the connection.
func serve(t *testing.T, answers ...string) served {
	s := served{filepath.Join(t.TempDir(), "greetd"), make(chan map[string]any, 100)}
	listener, err := net.Listen("unix", s.path)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { listener.Close() })
	go func() {
		for {
			link, err := listener.Accept()
			if err != nil {
				return
			}
			for {
				var size [4]byte
				if _, err := io.ReadFull(link, size[:]); err != nil {
					break
				}
				data := make([]byte, binary.NativeEndian.Uint32(size[:]))
				io.ReadFull(link, data)
				var request map[string]any
				if err := json.Unmarshal(data, &request); err != nil {
					request = map[string]any{"wrong": string(data)}
				}
				s.asked <- request
				answer := `{"type":"error","error_type":"error","description":"nothing under way"}`
				if len(answers) > 0 {
					answer, answers = answers[0], answers[1:]
				}
				if answer == "hang up" {
					break
				}
				if slow, found := strings.CutPrefix(answer, slowly); found {
					answer = slow
					time.Sleep(slowTime)
					link.SetReadDeadline(time.Now().Add(time.Millisecond))
					if _, err := link.Read(size[:1]); errors.Is(err, io.EOF) {
						s.asked <- map[string]any{"type": "hung up"}
					}
					link.SetReadDeadline(time.Time{})
				}
				link.Write(append(binary.NativeEndian.AppendUint32(nil, uint32(len(answer))), answer...))
			}
			link.Close()
		}
	}()
	return s
}

func (s served) login(name, password string) error {
	g := greetd{s.path, make([]byte, maxMessage), step}
	return g.login(context.Background(), name, []byte(password), session{id: "mgem", command: []string{"'mgem-session'"}, desktops: "MGEM:Hyprland"})
}

const (
	success = `{"type":"success"}`
	asks    = `{"type":"auth_message","auth_message_type":"secret","auth_message":"Password:"}`
	shows   = `{"type":"auth_message","auth_message_type":"visible","auth_message":"Code:"}`
	says    = `{"type":"auth_message","auth_message_type":"info","auth_message":"The account is locked"}`
	refuses = `{"type":"error","error_type":"auth_error","description":"AUTH_ERR"}`
	breaks  = `{"type":"error","error_type":"error","description":"no such user anna"}`
)

func TestLogin(t *testing.T) {
	s := serve(t, breaks, says, asks, success, success)
	if err := s.login("anna", "a\"b\\c\n\x01å😀"); err != nil {
		t.Fatal(err)
	}
	for _, want := range []map[string]any{
		{"type": "cancel_session"},
		{"type": "create_session", "username": "anna"},
		{"type": "post_auth_message_response"},
		{"type": "post_auth_message_response", "response": "a\"b\\c\n\x01å😀"},
		{"type": "start_session", "cmd": []any{"'mgem-session'"},
			"env": []any{"XDG_SESSION_TYPE=wayland", "XDG_SESSION_DESKTOP=mgem", "DESKTOP_SESSION=mgem", "XDG_CURRENT_DESKTOP=MGEM:Hyprland"}},
	} {
		if got := <-s.asked; !reflect.DeepEqual(got, want) {
			t.Errorf("%v, not %v", got, want)
		}
	}
}

// Every way to be refused looks the same and takes the same time, and leaves nothing under way.
func TestRefusals(t *testing.T) {
	for name, answers := range map[string][]string{
		"a wrong password": {asks, refuses}, "no such account": {breaks}, "locked": {says, refuses}, "expired": {asks, breaks},
		"more questions": {asks, asks}, "a code": {shows}, "no question at all": {success}, "only words": slices.Repeat([]string{says}, 30),
		"hangs up": {"hang up"}, "hangs up later": {asks, "hang up"}, "nonsense": {"[]"}, "not JSON": {asks, "{"},
	} {
		t.Run(name, func(t *testing.T) {
			t.Parallel()
			s, begun := serve(t, append([]string{success}, answers...)...), time.Now()
			if err := s.login("anna", "x"); err != errRefused {
				t.Error(err)
			}
			if took := time.Since(begun); took < step || took > step+step/2 {
				t.Error("it took", took)
			}
			var last map[string]any
			for len(s.asked) > 0 {
				if last = <-s.asked; last["type"] == "start_session" {
					t.Error("a session was started")
				}
			}
			if last["type"] != "cancel_session" && !strings.HasPrefix(name, "hangs up") {
				t.Error("it ended with", last)
			}
		})
	}
	s := serve(t, success, asks)
	if err := s.login("anna", strings.Repeat("x", maxAnswer+1)); err != errRefused {
		t.Error("a password that is too long:", err)
	}
	s = serve(t, success, asks, success, success)
	if err := s.login("anna", strings.Repeat("\x01", maxAnswer)); err != nil {
		t.Error("the longest:", err)
	}
}

// One that takes longer is told at the next multiple.
func TestSlowRefusal(t *testing.T) {
	s := serve(t)
	slow, _ := net.Listen("unix", s.path+"-slow")
	defer slow.Close()
	go func() {
		link, _ := slow.Accept()
		time.Sleep(step + step/4)
		link.Close()
	}()
	s.path += "-slow"
	begun := time.Now()
	if err := s.login("anna", "x"); err != errRefused {
		t.Error(err)
	}
	if took := time.Since(begun); took < 2*step || took > 2*step+step/2 {
		t.Error("it took", took)
	}
}

func TestOtherTroubles(t *testing.T) {
	s := serve(t, success, asks, success, breaks)
	if err := s.login("anna", "x"); err != errNoSession {
		t.Error(err)
	}
	s.path += "-not"
	if err := s.login("anna", "x"); err == nil || errors.Is(err, errRefused) {
		t.Error(err)
	}
}

func TestPeople(t *testing.T) {
	known := strings.Join([]string{
		"root:x:0:0:Super User:/root:/bin/bash", "daemon:x:2:2:Daemon:/:/usr/sbin/nologin",
		"erik2:x:1003:1003:Erik Lindqvist:/home/erik2:/bin/bash", "anna:x:1000:1000:Anna Lindqvist,Room 5,,:/home/anna:/bin/bash",
		"erik:x:1001:1001:Erik Lindqvist:/home/erik:/bin/zsh", "tricky:x:1002:1002:Erik Lindqvist (2):/home/t:",
		"nameless:x:1004:1004::/home/n:/bin/bash", "Bare:x:1005:1005:bare:/home/b:/bin/bash", "off:x:1006:1006:Off:/home/o:/bin/false",
		"turn:x:1007:1007:Eve \u202etxt\x1b[31m<b>:/home/turn:/bin/bash", "high:x:60001:60001:High:/home/high:/bin/bash", "nobody:x:65534:65534:Nobody:/:/bin/bash",
		"other:x:1010:1010:Other Shell:/home/o:/usr/bin/menu", "short:x:1008", "", "blank:x:1009:1009:\u200b \u3164:/home/blank:/bin/bash",
	}, "\n")
	const shells = "# those there are\n/bin/sh\n/bin/bash\n/bin/zsh\n/usr/sbin/nologin\n"
	got, err := accounts{known: known, shells: shells, limits: "# UID_MIN 5\nUID_MIN\t\t 1000\nUID_MAX 60000\n"}.people()
	want := []account{{1000, "anna", "Anna Lindqvist", "/bin/bash"}, {1001, "erik", "Erik Lindqvist", "/bin/zsh"},
		{1002, "tricky", "Erik Lindqvist (2)", "/bin/sh"}, {1003, "erik2", "Erik Lindqvist (3)", "/bin/bash"}, {1007, "turn", "Eve txt[31m<b>", "/bin/bash"}}
	if err != nil || !slices.Equal(got, want) {
		t.Errorf("%q, %v", got, err)
	}
	if got, _ := (accounts{known: known, shells: shells, limits: "UID_MIN 1003\nUID_MAX 1003\n"}).people(); len(got) != 1 {
		t.Errorf("%q", got)
	}
}

// Only persons who could log in otherwise are named, also one without a full name.
func TestUnlisted(t *testing.T) {
	known := "root:x:0:0::/root:/opt/fish\nanna:x:1000:1000:Anna Lindqvist:/home/a:/bin/bash\nerik:x:1001:1001::/home/e:/opt/fish\n" +
		"shut:x:1002:1002:Shut Out:/home/s:/usr/sbin/nologin\nempty:x:1003:1003::/home/m:\nnobody:x:65534:65534::/:/opt/fish\n"
	want := []string{"erik cannot log in at MGEM's login screen until /etc/shells has this line: /opt/fish"}
	if got := (accounts{known: known, shells: "/bin/sh\n/bin/bash\n"}).unlisted(); !slices.Equal(got, want) {
		t.Errorf("%q", got)
	}
}

// Nobody can have the login name of another shown by taking it for a full name, however it is written. Two words are a
// name, as many a login is made of them.
func TestPeopleAlike(t *testing.T) {
	const anna, erik = "annal:x:1000:1000:Anna Lindqvist:/home/a:/bin/bash\n", "erik:x:1001:1001:%:/home/e:/bin/bash\n"
	system := "polkitd:x:114:114:Polkit:/:/usr/sbin/nologin\nbob.b:x:1002:1002::/home/b:/bin/bash\n"
	for name, listed := range map[string]string{
		"annal": "", "AnnaL": "", "Anna-L.": "", "annal .": "", "Erik": "", "polkitd 1": "polkitd 1", "Bob B.": "Bob B.", "E. Rik": "E. Rik", "аnnаl": "", "ａｎｎａｌ": "", "a\u0301nnal": "", "annaI": "", "polkitd": "",
		"bob.b": "", "Annal Berg": "Annal Berg", "Anna": "Anna", "Åsa": "Åsa", "Аnna Lindqvist": "Аnna Lindqvist (2)", "安娜": "安娜",
	} {
		got, _ := accounts{known: anna + strings.Replace(erik, "%", name, 1) + system, shells: "/bin/bash"}.people()
		want := []account{{1000, "annal", "Anna Lindqvist", "/bin/bash"}}
		if listed != "" {
			want = append(want, account{1001, "erik", listed, "/bin/bash"})
		}
		if !slices.Equal(got, want) {
			t.Errorf("%q: %q", name, got)
		}
	}
}

func TestSessions(t *testing.T) {
	first, second := t.TempDir(), t.TempDir()
	put := func(folder, name string, lines ...string) {
		text := "[Desktop Entry]\n" + strings.Join(lines, "\n") + "\n"
		if err := os.WriteFile(filepath.Join(folder, name), []byte(text), 0o644); err != nil {
			t.Fatal(err)
		}
	}
	put(second, "mgem.desktop", "Name=MGEM", "Exec=mgem-session", "DesktopNames=MGEM;Hyprland;")
	put(second, "plasma.desktop", "Name=Plasma", `Exec=/usr/bin/start "a b\"c" %U 100%% it's $(id)`, "TryExec=sh", "DesktopNames=KDE;x$(id)")
	put(first, "gone.desktop", "Hidden=true")
	put(second, "gone.desktop", "Name=Gone", "Exec=gone")
	put(second, "hidden.desktop", "Name=Hidden", "Exec=x", "NoDisplay=true")
	put(second, "missing.desktop", "Name=Missing", "Exec=x", "TryExec=/no/such")
	put(second, "empty.desktop", "Name=Empty")
	put(second, "odd name.desktop", "Name=Odd", "Exec=x")
	put(second, "one.desktop", "Name=Same", "Exec=x")
	put(second, "two.desktop", "Name=Same", "Exec=x")
	os.Symlink("/dev/zero", filepath.Join(second, "zero.desktop"))
	got := sessions([]string{first, second, "/no/such"})
	want := []session{
		{"mgem", "MGEM", []string{"'mgem-session'"}, "MGEM:Hyprland"},
		{"plasma", "Plasma", []string{"'/usr/bin/start'", `'a b"c'`, "'100%'", `'it'\''s'`, "'$(id)'"}, ""},
		{"one", "Same (one)", []string{"'x'"}, ""}, {"two", "Same (two)", []string{"'x'"}, ""},
	}
	if !reflect.DeepEqual(got, want) {
		t.Errorf("%q", got)
	}
	for before, want := range map[string]string{"plasma": "plasma", "gone": "mgem", "": "mgem"} {
		if got := firstSession(got, before); got != want {
			t.Errorf("after %q: %q", before, got)
		}
	}
	if got := firstSession(got[1:], ""); got != "plasma" {
		t.Error(got)
	}
	for _, line := range []string{"", "  ", `"open`, `a "b\n"`, "a %", "%U", "a\nb"} {
		if got, err := words(line); err == nil {
			t.Errorf("%q: %q", line, got)
		}
	}
}

// The shell makes the same words of a command as the file has.
func FuzzWords(f *testing.F) {
	f.Add(`sh "a b" 'c' $HOME * ; id`)
	f.Fuzz(func(t *testing.T, line string) {
		found, err := words(line)
		if err != nil {
			return
		}
		said, err := exec.Command("sh", "-c", `printf '%s\0' `+strings.Join(found, " ")).Output()
		if got := strings.Count(string(said), "\x00"); err != nil || got != len(found) {
			t.Fatalf("%q: %q, %v", found, said, err)
		}
	})
}

// testDesk is a desk that writes to the channel, with greetd answering so.
func testDesk(t *testing.T, answers ...string) (*desk, chan state, served) {
	s, shown := serve(t, answers...), make(chan state, 20)
	in, out := io.Pipe()
	go func() {
		for reader := json.NewDecoder(in); ; {
			var one state
			if reader.Decode(&one) != nil {
				return
			}
			shown <- one
		}
	}()
	t.Cleanup(func() { out.Close() })
	d := &desk{people: []account{{1000, "anna", "Anna Lindqvist", ""}, {1001, "erik", "Erik Lindqvist", ""}},
		sessions: []session{{id: "mgem", name: "MGEM", command: []string{"'x'"}}}, kept: filepath.Join(t.TempDir(), "last.json"),
		greetd: greetd{s.path, make([]byte, maxMessage), step}, answer: make([]byte, maxLine), patience: 20 * step, out: json.NewEncoder(out)}
	return d, shown, s
}

func TestDesk(t *testing.T) {
	d, shown, s := testDesk(t, success, asks, refuses, success, success, asks, success, success)
	d.begin()
	if got := <-shown; len(got.People) != 2 || got.People[1].Name != "Erik Lindqvist" || got.Person != 0 || got.Session != "mgem" {
		t.Errorf("%+v", got)
	}
	for _, line := range []string{"", "{}", `{"person":3,"session":"mgem","answer":"x"}`, `{"person":0,"session":"mgem","answer":"x"}`,
		`{"person":1,"session":"mgem"}`, `{"person":"1","session":"mgem","answer":"x"}`} {
		d.told([]byte(line))
	}
	if len(shown) != 0 || len(s.asked) != 0 {
		t.Error("something came of nonsense")
	}
	d.told([]byte(`{"person":2,"session":"mgem","answer":"wrong"}`))
	if first, then := <-shown, <-shown; !first.Checking || then.Checking || then.Trouble != "refused" || then.Started {
		t.Errorf("%+v, %+v", first, then)
	}
	<-s.asked
	if got := (<-s.asked)["username"]; got != "erik" {
		t.Error(got)
	}
	d.told([]byte(`{"person":2,"session":"mgem","answer":"right"}`))
	if first, then := <-shown, <-shown; first.Trouble != "" || !then.Started {
		t.Errorf("%+v, %+v", first, then)
	}
	d.told([]byte(`{"person":1,"session":"mgem","answer":"again"}`))
	if len(shown) != 0 {
		t.Error("it went on after a login")
	}
	data, _ := os.ReadFile(d.kept)
	info, _ := os.Stat(d.kept)
	if string(data) != `{"person":1001,"session":"mgem"}`+"\n" || info.Mode().Perm() != 0o600 {
		t.Errorf("%s %v", data, info.Mode())
	}
	d.begin()
	if got := <-shown; got.Person != 2 {
		t.Errorf("the next time: %+v", got)
	}
	os.WriteFile(d.kept, []byte(`{"person":-1`), 0o600)
	d.begin()
	if got := <-shown; got.Person != 0 {
		t.Errorf("after a damaged file: %+v", got)
	}
}

// within returns what comes next, and fails when nothing does.
func within[T any](t *testing.T, from chan T) T {
	t.Helper()
	select {
	case got := <-from:
		return got
	case <-time.After(10 * slowTime):
		t.Fatal("nothing came")
		panic("not reached")
	}
}

// A check that is given up is seen to its end, and nobody is logged in by it. greetd crashes when it is left alone.
func TestGivenUp(t *testing.T) {
	const right = `{"person":1,"session":"mgem","answer":"right"}`
	for name, c := range map[string]struct {
		answers []string
		slow    bool
		// what greetd is asked in all, with the check that comes after.
		asked []string
	}{
		"refused at last":   {[]string{success, asks, slowly + refuses}, false, []string{"cancel", "create", "post", "cancel"}},
		"accepted at last":  {[]string{success, asks, slowly + success}, false, []string{"cancel", "create", "post", "cancel"}},
		"before a question": {[]string{success, slowly + asks}, false, []string{"cancel", "create", "cancel"}},
		"before anything":   {[]string{slowly + success}, false, []string{"cancel", "cancel"}},
		"too slow":          {[]string{success, asks, slowly + refuses}, true, []string{"cancel", "create", "post", "cancel"}},
	} {
		t.Run(name, func(t *testing.T) {
			t.Parallel()
			d, shown, s := testDesk(t, append(slices.Clone(c.answers), success, success, asks, success, success)...)
			d.told([]byte(`{"stop":true}`))
			if c.slow {
				d.patience = step / 2
			}
			begun, trouble := time.Now(), ""
			d.told([]byte(right))
			if got := within(t, shown); !got.Checking || got.Waiting {
				t.Errorf("%+v", got)
			}
			if c.slow {
				trouble = "slow"
			} else {
				time.Sleep(step / 2)
				d.told([]byte(`{"stop":true}`))
			}
			if got := within(t, shown); got.Checking || !got.Waiting || got.Trouble != trouble || time.Since(begun) > step {
				t.Errorf("given up after %v: %+v", time.Since(begun), got)
			}
			d.told([]byte(right))
			d.told([]byte(`{"stop":true}`))
			if got := within(t, shown); got.Checking || got.Waiting || got.Started || got.Trouble != trouble {
				t.Errorf("ended: %+v", got)
			}
			// Not when PAM was done, which could tell something.
			if took := time.Since(begun); took < 3*step || took > 3*step+step/2 {
				t.Error("it took", took)
			}
			for _, want := range c.asked {
				if got := (within(t, s.asked))["type"].(string); !strings.HasPrefix(got, want) {
					t.Errorf("%s, not %s", got, want)
				}
			}
			d.patience = 20 * step
			d.told([]byte(right))
			if within(t, shown); !(within(t, shown)).Started {
				t.Error("the next one was not logged in")
			}
		})
	}
}

// The program outlives its window until greetd has answered.
func TestWindowGone(t *testing.T) {
	d, shown, s := testDesk(t, success, asks, slowly+refuses)
	d.told([]byte(`{"person":1,"session":"mgem","answer":"x"}`))
	<-shown
	begun := time.Now()
	time.Sleep(step / 2)
	d.end()
	if took := time.Since(begun); took < slowTime {
		t.Error("it ended after", took)
	}
	for _, want := range []string{"cancel_session", "create_session", "post_auth_message_response", "cancel_session"} {
		if got := (<-s.asked)["type"]; got != want {
			t.Errorf("%s, not %s", got, want)
		}
	}
	if len(shown) != 0 {
		t.Errorf("it told %+v", <-shown)
	}
}

// Whatever lies where the last choice is kept, the login screen comes.
func TestOddLastChoice(t *testing.T) {
	d, shown, _ := testDesk(t)
	other := filepath.Join(t.TempDir(), "other")
	os.WriteFile(other, []byte(`{"person":1001}`), 0o600)
	for name, put := range map[string]func() error{
		"a pipe": func() error { return syscall.Mkfifo(d.kept, 0o600) }, "a folder": func() error { return os.Mkdir(d.kept, 0o700) },
		"a link": func() error { return os.Symlink(other, d.kept) }, "a device": func() error { return os.Symlink("/dev/zero", d.kept) },
		"a large file": func() error {
			return os.WriteFile(d.kept, []byte(`{"person":1001}`+strings.Repeat(" ", maxKept)), 0o600)
		},
	} {
		if err := put(); err != nil {
			t.Fatal(err)
		}
		go d.begin()
		select {
		case got := <-shown:
			if got.Person != 0 || len(got.People) != 2 {
				t.Errorf("%s: %+v", name, got)
			}
		case <-time.After(5 * time.Second):
			t.Fatal("it waits for", name)
		}
		os.Remove(d.kept)
	}
}

// Pictures come by themselves after the first state, of those who can be chosen and of nobody else.
func TestFaces(t *testing.T) {
	var out strings.Builder
	d := &desk{people: []account{{1000, "anna", "Anna Lindqvist", ""}, {1001, "bo", "Bo Berg", ""}, {1002, "erik", "Erik Lindqvist", ""}},
		out: json.NewEncoder(&out)}
	var asked []string
	of := func(login string) (face.Face, error) {
		asked = append(asked, login)
		switch login {
		case "anna":
			return face.Face{}, os.ErrNotExist
		case "bo":
			return face.Face{}, errors.New("strange")
		}
		return face.Face{Drawing: "fox", Picture: "data:"}, nil
	}
	d.showFaces(of)
	if out.String() != `{"faces":[{"id":3,"drawing":"fox","picture":"data:"}]}`+"\n" || !slices.Equal(asked, []string{"anna", "bo", "erik"}) {
		t.Errorf("%s of %v", out.String(), asked)
	}
	out.Reset()
	d.gone = true
	d.showFaces(of)
	if out.Len() > 0 {
		t.Error("a window that is gone is told")
	}
}

// What is typed is taken while a picture is still being read.
func TestSlowFaces(t *testing.T) {
	d, _, s := testDesk(t, success, asks, success, success)
	in, window := io.Pipe()
	slow, done := make(chan struct{}), make(chan struct{})
	go func() {
		d.serve(in, make([]byte, maxLine), func(string) (face.Face, error) {
			<-slow
			return face.Face{}, os.ErrNotExist
		})
		close(done)
	}()
	go window.Write([]byte(`{"login":"anna","session":"mgem","answer":"x"}` + "\n"))
	select {
	case <-s.asked:
	case <-time.After(5 * time.Second):
		t.Error("nothing is taken before the pictures are there")
	}
	close(slow)
	window.Close()
	<-done
}

// Nothing that is printed has a login name, also not one that was typed.
func TestNoLoginNames(t *testing.T) {
	d, shown, s := testDesk(t, success, asks, success, success)
	d.begin()
	d.told([]byte(`{"login":"anna","session":"mgem","answer":"x"}`))
	<-s.asked
	if got := (<-s.asked)["username"]; got != "anna" {
		t.Error(got)
	}
	for range 3 {
		if data, _ := json.Marshal(<-shown); strings.Contains(string(data), "anna") {
			t.Errorf("%s", data)
		}
	}
	if data, _ := os.ReadFile(d.kept); string(data) != `{"person":0,"session":"mgem"}`+"\n" {
		t.Errorf("%s", data)
	}
}
