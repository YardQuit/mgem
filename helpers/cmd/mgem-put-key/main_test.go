// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"context"
	"encoding/json"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"testing"
	"time"
)

// tests/put_key.sh checks the same against real computers. What is here are the logs and moments that are hard to come
// by there.

const (
	ourPrint   = "SHA256:q7Vd2mKfR0sXb9cJHn4tLw8yPzE1aUo6GiN3rTeYxkM"
	otherPrint = "SHA256:Hf3pQm8zLc1VdR6tYw9bXn2sKj5gAe7uTo4iNh0rEyD"
)

func TestWhatALogSays(t *testing.T) {
	const accepts = "debug1: Server accepts key: /k ED25519 "
	const logged = "Authenticated to box ([192.0.2.1]:22) using \"publickey\".\n"
	for name, one := range map[string]struct {
		log   string
		holds func(findings) bool
	}{
		"nothing": {"", func(f findings) bool { return !f.loggedIn && !f.knows && f.methods == nil }},
		"this key": {accepts + ourPrint + " explicit\n" + logged,
			func(f findings) bool { return f.loggedIn && f.knows }},
		"another key": {accepts + otherPrint + " explicit\n" + logged,
			func(f findings) bool { return !f.loggedIn && !f.knows }},
		"this key refused and another one taken": {accepts + ourPrint + " explicit\n" +
			"debug1: Authentications that can continue: publickey\n" +
			"debug1: Offering public key: /o ED25519 " + otherPrint + "\n" + logged,
			func(f findings) bool { return !f.loggedIn && f.knows && f.turnedDown }},
		"a longer fingerprint that begins the same": {accepts + ourPrint + "x explicit\n" + logged,
			func(f findings) bool { return !f.knows }},
		"no key at all": {"Authenticated to box ([192.0.2.1]:22) using \"none\".\n",
			func(f findings) bool { return !f.loggedIn }},
		"words of another computer": {"debug1: x " + accepts + ourPrint + "\nx " + logged,
			func(f findings) bool { return !f.loggedIn && !f.knows }},
		"found in the second place": {"No ED25519 host key is known for box and you have requested strict checking.\n",
			func(f findings) bool { return !f.unverified }},
		"a certificate for this key": {"debug1: Server accepts key: /k-cert.pub ED25519-CERT " + ourPrint +
			" explicit\n" + logged,
			func(f findings) bool { return !f.loggedIn && !f.knows }},
		"taken back": {"OpenSSH_10.6p1\ndebug1: Connection established.\nHost key ED25519 x revoked by file /r\n" +
			"Host key verification failed.\n",
			func(f findings) bool {
				return f.unverified && f.connected && strings.HasSuffix(f.reason, "by file /r")
			}},
		"held off": {"debug1: kex_exchange_identification: banner line 0: Not allowed at this time\n",
			func(f findings) bool { return f.heldOff }},
	} {
		if found := read(one.log, ourPrint); !one.holds(found) {
			t.Errorf("%s: %+v", name, found)
		}
	}
}

func TestNameOfTheFingerprint(t *testing.T) {
	for want, to := range map[string]place{
		"box": {address: "Box", port: "22"}, "[box]:2222": {address: "box", port: "2222"},
		"other": {address: "box", port: "2222", alias: "other"}, "[fe80::1]:23": {address: "fe80::1", port: "23"},
	} {
		if got := to.keptAs(); got != want {
			t.Errorf("%+v is kept as %s, not %s", to, got, want)
		}
	}
}

func TestAddLine(t *testing.T) {
	folder := t.TempDir()
	for before, want := range map[string]string{"": "new\n", "old\n": "old\nnew\n", "old": "old\nnew\n"} {
		path := filepath.Join(folder, fmt.Sprintf("sub%x", before), "known")
		if before != "" {
			os.Mkdir(filepath.Dir(path), 0o700)
			os.WriteFile(path, []byte(before), 0o644)
		}
		if err := addLine(path, []byte("new\n")); err != nil {
			t.Fatal(err)
		}
		if got, _ := os.ReadFile(path); string(got) != want {
			t.Errorf("%q became %q", before, got)
		}
	}
	if err := addLine(folder, []byte("new\n")); err == nil {
		t.Error("a folder was written to")
	}
}

// standIn puts scripts in the place of ssh and of ssh-copy-id, and returns the job for them.
func standIn(t *testing.T, ssh, copy string) (string, string) {
	folder := t.TempDir()
	t.Setenv("XDG_RUNTIME_DIR", folder)
	write := func(name, text string) string {
		path := filepath.Join(folder, name)
		if err := os.WriteFile(path, []byte("#!/usr/bin/bash\n"+text), 0o700); err != nil {
			t.Fatal(err)
		}
		return path
	}
	before := []string{sshProgram, copyProgram, keygenProgram}
	t.Cleanup(func() { sshProgram, copyProgram, keygenProgram = before[0], before[1], before[2] })
	sshProgram = write("ssh", `ROOT="$XDG_RUNTIME_DIR" log="$3"
if [ "$1" = -G ]; then
    printf 'user anna\nhostname box\nport 22\nuserknownhostsfile %s/known\n' "$ROOT"
    exit
fi
`+ssh)
	copyProgram = write("copy", copy)
	asked, _ := json.Marshal(job{Key: "/k", Line: "ssh-ed25519 AAAA", Print: ourPrint, Name: "box", Host: "box"})
	return folder, string(asked) + "\n"
}

func TestAnswersToAnEarlierState(t *testing.T) {
	_, begin := standIn(t, `echo "debug1: Authentications that can continue: publickey" > "$log"; exit 255`, "exit 1")
	in, answers := io.Pipe()
	told, out := io.Pipe()
	ended := make(chan error, 1)
	go func() { ended <- run(context.Background(), []string{"/askpass"}, in, out) }()
	go io.WriteString(answers, begin)
	states := json.NewDecoder(told)
	next := func() state {
		var one state
		if err := states.Decode(&one); err != nil {
			t.Fatal(err)
		}
		return one
	}
	if one := next(); one.State != "keysonly" || one.Turn != 1 {
		t.Fatalf("%+v", one)
	}
	io.WriteString(answers, "1 again\n")
	if one := next(); one.Turn != 2 {
		t.Fatalf("%+v", one)
	}
	for _, line := range []string{"1 again", "3 again", "again", "2 same", "2 forget", "2  again", "2 again "} {
		io.WriteString(answers, line+"\n")
		time.Sleep(10 * time.Millisecond)
	}
	came := make(chan state, 1)
	go func() {
		var one state
		states.Decode(&one)
		came <- one
	}()
	select {
	case one := <-came:
		t.Fatalf("one of them was taken: %+v", one)
	case <-time.After(300 * time.Millisecond):
	}
	answers.Close()
	if err := <-ended; err == nil {
		t.Error("it ended as if the key were there")
	}
}

func TestAStopLeavesNothing(t *testing.T) {
	// One that does not listen to being told to end, with a child of its own.
	folder, begin := standIn(t, `trap "" TERM; sleep 60 & echo $! > "$XDG_RUNTIME_DIR/child"; wait; wait`, "")
	grace = 100 * time.Millisecond
	t.Cleanup(func() { grace = time.Second })
	in, answers := io.Pipe()
	ended := make(chan error, 1)
	go func() { ended <- run(context.Background(), []string{"/askpass"}, in, io.Discard) }()
	io.WriteString(answers, begin)
	child := ""
	for range 100 {
		time.Sleep(20 * time.Millisecond)
		text, _ := os.ReadFile(filepath.Join(folder, "child"))
		if child = strings.TrimSpace(string(text)); child != "" {
			break
		}
	}
	answers.Close()
	select {
	case <-ended:
	case <-time.After(3 * time.Second):
		t.Fatal("it does not end")
	}
	time.Sleep(50 * time.Millisecond)
	if stat, err := os.ReadFile("/proc/" + child + "/stat"); err == nil && !strings.Contains(string(stat), ") Z ") {
		t.Errorf("a child is left: %s", stat)
	}
	if left, _ := filepath.Glob(folder + "/mgem-keys-*"); len(left) != 0 {
		t.Errorf("%v is left", left)
	}
}

func TestSlowAndLong(t *testing.T) {
	patience = 300 * time.Millisecond
	t.Cleanup(func() { patience = 45 * time.Second })
	for name, script := range map[string]string{"slow": "sleep 20", "long": "yes; exit"} {
		t.Run(name, func(t *testing.T) {
			_, begin := standIn(t, script, "")
			in, answers := io.Pipe()
			told, out := io.Pipe()
			go run(context.Background(), []string{"/askpass"}, in, out)
			go io.WriteString(answers, begin)
			var one state
			json.NewDecoder(told).Decode(&one)
			if one.State != "unreached" {
				t.Errorf("%+v", one)
			}
			answers.Close()
		})
	}
}

func TestWhatIsNoJob(t *testing.T) {
	for _, line := range []string{"", "x\n", "{}\n", `{"Key":"k","Line":"x","Print":"y","Host":"z"}` + "\n"} {
		if err := run(context.Background(), []string{"/askpass"}, strings.NewReader(line), io.Discard); err == nil {
			t.Errorf("%q was taken", line)
		}
	}
	if err := run(context.Background(), []string{"askpass"}, strings.NewReader(""), io.Discard); err == nil {
		t.Error("a path that is not whole was taken")
	}
}

// saysUnknown is an ssh that does not know the computer, and that writes what is in the file "says" as its fingerprint.
const saysUnknown = `case "$2" in
StrictHostKeyChecking=accept-new) file="${4#*=}"; cat "$ROOT/says" > "${file//\"}"; exit 255 ;;
esac
{ echo "No ED25519 host key is known for box and you have requested strict checking."
echo "Host key verification failed."; } > "$log"
exit 255`

// knowsOne is an ssh-keygen that finds the name on each line that begins with it, of a key with one fingerprint, and
// first does what is in the file "meanwhile".
const knowsOne = `#!/usr/bin/bash
[ "${*: -1}" = "$XDG_RUNTIME_DIR/known" ] && [ -e "$XDG_RUNTIME_DIR/meanwhile" ] && . "$XDG_RUNTIME_DIR/meanwhile"
grep -n "^box " "${*: -1}" | while IFS=: read -r number _; do
    printf '# Host box found: line %s \nbox ED25519 ` + ourPrint + `\n' "$number"
done
exit "${code:-0}"`

// talk runs the program, and returns what gives it the next answer and returns the state that follows.
func talk(t *testing.T, begin string) func(string) state {
	in, answers := io.Pipe()
	told, out := io.Pipe()
	go func() {
		run(context.Background(), []string{"/askpass"}, in, out)
		out.Close()
	}()
	t.Cleanup(func() {
		answers.Close()
		io.Copy(io.Discard, told)
	})
	states := json.NewDecoder(told)
	return func(answer string) state {
		if answer == "" {
			answer = begin
		}
		io.WriteString(answers, answer)
		var one state
		states.Decode(&one)
		return one
	}
}

func TestOnlyWhatWasShownIsKept(t *testing.T) {
	const line = "box ssh-ed25519 AAAA\n"
	for says, want := range map[string]string{
		line: "unknown", line + "other ssh-ed25519 BBBB\n": "unreached", "": "unreached",
		"elsewhere ssh-ed25519 AAAA\n": "unreached",
	} {
		t.Run(want, func(t *testing.T) {
			folder, begin := standIn(t, saysUnknown, "exit 1")
			keygenProgram = filepath.Join(folder, "keygen")
			os.WriteFile(keygenProgram, []byte(knowsOne), 0o700)
			os.WriteFile(filepath.Join(folder, "says"), []byte(says), 0o600)
			next := talk(t, begin)
			if one := next(""); one.State != want {
				t.Errorf("%q: %+v", says, one)
			}
			if want != "unknown" {
				return
			}
			next("1 same\n")
			if kept, _ := os.ReadFile(filepath.Join(folder, "known")); string(kept) != line {
				t.Errorf("%q is kept", kept)
			}
		})
	}
}

func TestNothingIsKeptBesideAnother(t *testing.T) {
	const line = "box ssh-ed25519 AAAA\n"
	folder, begin := standIn(t, saysUnknown, "exit 1")
	keygenProgram = filepath.Join(folder, "keygen")
	os.WriteFile(keygenProgram, []byte(knowsOne), 0o700)
	os.WriteFile(filepath.Join(folder, "says"), []byte(line), 0o600)
	next := talk(t, begin)
	if one := next(""); one.State != "unknown" {
		t.Fatalf("%+v", one)
	}
	// Something else has written one while the person compared them.
	known := filepath.Join(folder, "known")
	os.WriteFile(known, []byte("box ssh-ed25519 BBBB\n"), 0o600)
	next("1 same\n")
	if kept, _ := os.ReadFile(known); string(kept) != "box ssh-ed25519 BBBB\n" {
		t.Errorf("%q is kept", kept)
	}
}

func TestFilesThatCannotBeSearched(t *testing.T) {
	folder, begin := standIn(t, saysUnknown, "exit 1")
	keygenProgram = filepath.Join(folder, "keygen")
	os.WriteFile(keygenProgram, []byte(knowsOne), 0o700)
	os.WriteFile(filepath.Join(folder, "says"), []byte("box ssh-ed25519 AAAA\n"), 0o600)
	os.WriteFile(filepath.Join(folder, "known"), nil, 0o600)
	os.WriteFile(filepath.Join(folder, "meanwhile"), []byte("code=255\n"), 0o600)
	if one := talk(t, begin)(""); one.State != "unsure" {
		t.Errorf("%+v", one)
	}
}

func TestForgettingInAFileThatChanges(t *testing.T) {
	folder, _ := standIn(t, "", "")
	keygenProgram = filepath.Join(folder, "keygen")
	os.WriteFile(keygenProgram, []byte(knowsOne), 0o700)
	known := filepath.Join(folder, "known")
	os.WriteFile(known, []byte("box ssh-ed25519 AAAA\n"), 0o600)
	os.WriteFile(filepath.Join(folder, "meanwhile"), []byte(`echo "other ssh-ed25519 BBBB" >> "${*: -1}"`), 0o600)
	e := &errand{folder: folder, to: &place{address: "box", port: "22"}}
	if err := e.takeAway(context.Background(), known); err == nil {
		t.Error("it was written over")
	}
	if kept, _ := os.ReadFile(known); string(kept) != "box ssh-ed25519 AAAA\nother ssh-ed25519 BBBB\n" {
		t.Errorf("%q is left", kept)
	}
}

func TestWhatIsHandedOn(t *testing.T) {
	for name, value := range map[string]string{"HOME": "/h", "DRY_RUN": "1", "SSH_PORT": "9", "SET_X": "x",
		"LD_PRELOAD": "l", "BASH_FUNC_ssh%%": "() { :; }", "SHELLOPTS": "xtrace", "PATH": ":/h/bin:.:bin:/usr/bin:",
		"XDG_STATE_HOME": "/h/s", "XDG_DATA_HOME": "/h/d", "XDG_CACHE_HOME": "/h/c", "KRB5CCNAME": "/h/k"} {
		t.Setenv(name, value)
	}
	all := environment("MORE=1")
	// Settings of SSH can name files by these.
	for _, one := range []string{"XDG_STATE_HOME=/h/s", "XDG_DATA_HOME=/h/d", "XDG_CACHE_HOME=/h/c", "KRB5CCNAME=/h/k"} {
		if !slices.Contains(all, one) {
			t.Errorf("%s is not", one)
		}
	}
	for _, one := range all {
		name, value, _ := strings.Cut(one, "=")
		if name == "PATH" && value == "/usr/bin:/usr/local/bin:/h/bin" || name == "MORE" || slices.Contains(handed, name) {
			continue
		}
		t.Errorf("%s is", one)
	}
}

func TestWithoutAFolderInMemory(t *testing.T) {
	t.Chdir(t.TempDir())
	os.Mkdir("here", 0o700)
	for _, folder := range []string{"", "here"} {
		t.Setenv("XDG_RUNTIME_DIR", folder)
		if path, leave, err := workplace(); err == nil {
			leave()
			t.Errorf("%s was made", path)
		}
	}
}

func TestAFloodIsCutOff(t *testing.T) {
	folder, _ := standIn(t, "", "")
	e := &errand{folder: folder}
	for name, out := range map[string]*strings.Builder{"printed": {}, "said": nil} {
		to := io.Writer(out)
		if out == nil {
			to = nil
		}
		if ended := e.run(context.Background(), to, nil, "/usr/bin/yes"); !ended.slow {
			t.Errorf("%s: %+v", name, ended)
		}
		if out != nil && out.Len() > mostSaid || size(filepath.Join(folder, "said")) > mostSaid {
			t.Errorf("%s: more than that is taken", name)
		}
	}
}

func TestNameTakenAway(t *testing.T) {
	const key = " ssh-ed25519 AAAA remark\n"
	for before, want := range map[string]string{
		"box" + key:                 "",
		"BOX,other,192.0.2.1" + key: "other,192.0.2.1" + key,
		"*.example,b*,box" + key:    "!box,*.example,b*" + key,
		"|1|abc=|def=" + key:        "",
		"box\tssh-ed25519 AAAA\n":   "",
		"\tb,box\tx\tAAAA\n":        "b\tx\tAAAA\n",
	} {
		got := string(without([]byte("first x y\n"+before+"last x y"), []int{2}, "box"))
		if got != "first x y\n"+want+"last x y" {
			t.Errorf("%q became %q", before, got)
		}
	}
}

func TestWhichFileIsMeant(t *testing.T) {
	folder := t.TempDir()
	os.Mkdir(folder+"/a ", 0o700)
	for names, want := range map[string]string{
		"/h/known_hosts /h/known_hosts2": "/h/known_hosts", "/h/known_hosts": "/h/known_hosts", "/h/my hosts": "",
		"none": "", "/dev/null /h/k": "", "known": "", "/h/a  b": "", folder + "/a /known": "", "": "",
	} {
		if got := firstFile(names); got != want {
			t.Errorf("%q is taken as %q, not %q", names, got, want)
		}
	}
	all := filesMeant("/h/my hosts /g")
	if want := []string{"/h/my", "/h/my hosts", "/h/my hosts /g", "/g"}; !slices.Equal(all, want) {
		t.Errorf("%q are looked into, not %q", all, want)
	}
}
