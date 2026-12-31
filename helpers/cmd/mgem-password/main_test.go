// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"bufio"
	"encoding/json"
	"io"
	"os"
	"path/filepath"
	"strings"
	"syscall"
	"testing"
	"time"
)

// likePasswd is a program that asks as passwd does. The password is "old" until it is in the file changed.
const likePasswd = `#!/bin/sh
cd "${0%/*}" || exit 1
echo $$ >> started
fail() { echo "passwd: Authentication token manipulation error"; echo "passwd: password unchanged"; exit 10; }
printf 'Current password: '; read -r old || fail
[ "$old" = old ] || fail
printf 'New password: '; read -r new || fail
case "$new" in
short) echo "BAD PASSWORD: The password is shorter than 8 characters"; fail ;;
odd) echo "BAD PASSWORD: It smells"; fail ;;
soon) echo "You must wait longer to change your password."; fail ;;
esac
printf 'Retype new password: '; read -r again || fail
[ "$new" = "$again" ] || { echo "Sorry, passwords do not match."; fail; }
[ ! -e slow ] || sleep 1
echo "$new" > changed
echo "passwd: password updated successfully"
`

// talk is a window that speaks with the program under test.
type talk struct {
	t      *testing.T
	folder string
	in     *io.PipeWriter
	out    *bufio.Scanner
	done   chan error
}

func begin(t *testing.T, script string) *talk {
	t.Helper()
	folder := t.TempDir()
	if err := os.WriteFile(filepath.Join(folder, "passwd"), []byte(script), 0o700); err != nil {
		t.Fatal(err)
	}
	theirs, in := io.Pipe()
	from, out := io.Pipe()
	w := &talk{t: t, folder: folder, in: in, out: bufio.NewScanner(from), done: make(chan error, 1)}
	go func() {
		err := run(theirs, out, filepath.Join(folder, "passwd"))
		out.Close()
		w.done <- err
	}()
	t.Cleanup(func() { in.Close() })
	return w
}

// told reads the next state in which something is asked or has come to an end.
func (w *talk) told() state {
	w.t.Helper()
	for w.out.Scan() {
		var now state
		if err := json.Unmarshal(w.out.Bytes(), &now); err != nil {
			w.t.Fatal(err)
		}
		if now != (state{}) {
			return now
		}
	}
	w.t.Fatal("nothing more is told")
	return state{}
}

func (w *talk) enter(answer string) {
	line, _ := json.Marshal(map[string]string{"answer": answer})
	w.in.Write(append(line, '\n'))
}

func (w *talk) expect(want state) {
	w.t.Helper()
	if got := w.told(); got != want {
		w.t.Fatalf("%+v, not %+v", got, want)
	}
}

func (w *talk) file(name string) string {
	content, _ := os.ReadFile(filepath.Join(w.folder, name))
	return string(content)
}

func (w *talk) end() {
	w.t.Helper()
	select {
	case err := <-w.done:
		if err != nil {
			w.t.Fatal(err)
		}
	case <-time.After(5 * time.Second):
		w.t.Fatal("it does not end")
	}
}

func TestChange(t *testing.T) {
	w := begin(t, likePasswd)
	w.expect(state{Asks: "present"})
	w.enter("wrong")
	w.expect(state{Asks: "present", Trouble: "present"})
	w.enter("old")
	w.expect(state{Asks: "new"})
	w.enter("short")
	// The present one is not asked for again.
	w.expect(state{Asks: "new", Trouble: "refused", refusal: refusal{Reason: "short", Least: 8}})
	w.enter("odd")
	w.expect(state{Asks: "new", Trouble: "refused", refusal: refusal{Reason: "other", Detail: "It smells"}})
	w.enter("two\nlines")
	w.expect(state{Asks: "new", Trouble: "refused", refusal: refusal{Reason: "signs"}})
	w.enter("de\x7flete")
	w.expect(state{Asks: "new", Trouble: "refused", refusal: refusal{Reason: "signs"}})
	w.enter(strings.Repeat("a", maxAnswer+1))
	w.expect(state{Asks: "new", Trouble: "refused", refusal: refusal{Reason: "signs"}})
	w.enter("fresh one")
	w.expect(state{Asks: "again"})
	w.enter("fresh two")
	w.expect(state{Asks: "new", Trouble: "differ"})
	w.enter("fresh \"å\" one")
	w.expect(state{Asks: "again"})
	w.enter("fresh \"å\" one")
	w.expect(state{Changed: true})
	w.end()
	if got := w.file("changed"); got != "fresh \"å\" one\n" {
		t.Errorf("%q", got)
	}
}

func TestTooEarly(t *testing.T) {
	w := begin(t, likePasswd)
	w.told()
	w.enter("old")
	w.told()
	w.enter("soon")
	w.expect(state{Trouble: "early"})
	w.end()
}

// A window that is closed leaves the password as it was, and no passwd behind.
func TestClosedBefore(t *testing.T) {
	for _, answers := range [][]string{{}, {"old"}, {"old", "fresh one"}} {
		w := begin(t, likePasswd)
		w.told()
		for _, answer := range answers {
			w.enter(answer)
			w.told()
		}
		w.in.Close()
		w.end()
		if w.file("changed") != "" {
			t.Errorf("changed after %v", answers)
		}
		if id := strings.TrimSpace(w.file("started")); id == "" || strings.Contains(id, "\n") {
			t.Errorf("started: %q", id)
		} else if _, err := os.Stat("/proc/" + id); err == nil {
			t.Errorf("passwd is still there after %v", answers)
		}
	}
}

// With the last answer given, it is seen to its end.
func TestClosedAfter(t *testing.T) {
	w := begin(t, likePasswd)
	os.WriteFile(filepath.Join(w.folder, "slow"), nil, 0o600)
	for _, answer := range []string{"old", "fresh one", "fresh one"} {
		w.told()
		w.enter(answer)
	}
	w.in.Close()
	w.expect(state{Changed: true})
	w.end()
	if w.file("changed") != "fresh one\n" {
		t.Error("it was ended halfway")
	}
}

// Neither a crash nor the person's other programs get at what is typed.
func TestClosedMemory(t *testing.T) {
	w := begin(t, likePasswd)
	w.told()
	open, _, failure := syscall.RawSyscall(syscall.SYS_PRCTL, syscall.PR_GET_DUMPABLE, 0, 0)
	var core syscall.Rlimit
	if err := syscall.Getrlimit(syscall.RLIMIT_CORE, &core); open != 0 || failure != 0 || err != nil || core.Max != 0 {
		t.Errorf("open: %d, a crash leaves %d", open, core.Max)
	}
}

// Without a password nobody asks for the present one.
func TestNoneYet(t *testing.T) {
	w := begin(t, strings.Replace(likePasswd, "printf 'Current password: '; read -r old", "old=old", 1))
	for _, want := range []string{"new", "again"} {
		w.expect(state{Asks: want})
		w.enter("fresh one")
	}
	w.expect(state{Changed: true})
}

// What is not understood gets no password.
func TestUnknown(t *testing.T) {
	was := unknownTime
	unknownTime = 200 * time.Millisecond
	defer func() { unknownTime = was }()
	for _, asked := range []string{"PIN of the card: ", "Password for the bank: ", "Current password"} {
		w := begin(t, "#!/bin/sh\ncd \"${0%/*}\"\nprintf '"+asked+"'; read -r it; echo \"$it\" > got\n")
		w.expect(state{Trouble: "unable"})
		w.end()
		if w.file("got") != "" {
			t.Errorf("%s got an answer", asked)
		}
	}
	w := begin(t, strings.Replace(likePasswd, "New password: ", "Token of the new card: ", 1))
	w.told()
	w.enter("old")
	w.expect(state{Trouble: "unable"})
}

func TestSilent(t *testing.T) {
	was := patience
	patience = 200 * time.Millisecond
	defer func() { patience = was }()
	w := begin(t, "#!/bin/sh\nexec sleep 20\n")
	w.expect(state{Trouble: "unable"})
	w.end()
}

// A passwd that is busy with something is not waited for once the window is closed.
func TestClosedMeanwhile(t *testing.T) {
	w := begin(t, "#!/bin/sh\nexec sleep 20\n")
	w.in.Close()
	w.end()
}

func TestNoPasswd(t *testing.T) {
	w := begin(t, "")
	w.expect(state{Trouble: "unable"})
	w.end()
}

// An answer is only taken for what was asked: one that comes meanwhile does not count for the next question.
func TestNotAsked(t *testing.T) {
	w := begin(t, likePasswd)
	w.expect(state{Asks: "present"})
	// The states between come only when they are read, so this one cannot have been asked yet.
	w.enter("wrong")
	w.in.Write([]byte("{\"answer\":\"other\"}\nnonsense\n{\"other\":1}\n"))
	w.expect(state{Asks: "present", Trouble: "present"})

	c := change{answer: make([]byte, maxAnswer+1), typed: make(chan int, 2)}
	c.told([]byte(`{"answer":"early"}`))
	c.asked = true
	c.told([]byte(`{"answer":"first"}`))
	c.told([]byte(`{"answer":"other"}`))
	if got := string(c.answer[:5]); len(c.typed) != 1 || got != "first" {
		t.Errorf("%d answers, %q", len(c.typed), got)
	}
}

func TestKindOf(t *testing.T) {
	for said, want := range map[string]string{
		"": "", "Current password: ": "present", "(current) UNIX password: ": "present", "Old Password: ": "present", "New password: ": "new",
		"BAD PASSWORD: it is\nNew password: ": "new", "Retype new password: ": "again", "Re-enter new password: ": "again",
		"Enter new password: ": "new", "New password:": "new", "Current password: \n": "", "BAD PASSWORD: it is": "unknown",
		"One-time code: ": "unknown", "Password: ": "unknown", "New card: ": "unknown", "Current password for the renewed card? ": "unknown",
	} {
		if got := kindOf(said); got != want {
			t.Errorf("%q: %q, not %q", said, got, want)
		}
	}
}

func TestVerdict(t *testing.T) {
	const end = "passwd: Authentication token manipulation error\npasswd: password unchanged\n"
	refused := func(reason string, least int, detail string) state {
		return state{Trouble: "refused", refusal: refusal{reason, least, detail}}
	}
	for _, one := range []struct {
		last, said string
		want       state
	}{
		{"present", end, state{Trouble: "present"}},
		{"present", "You must wait longer to change your password.\n" + end, state{Trouble: "early"}},
		{"present", "Your account has expired; please contact your system administrator.\n" + end,
			state{Trouble: "unable", refusal: refusal{Reason: "other", Detail: "Your account has expired; please contact your system administrator."}}},
		{"new", "BAD PASSWORD: The password is shorter than 12 characters\n" + end, refused("short", 12, "")},
		{"new", "BAD PASSWORD: is too short\n" + end, refused("short", 0, "")},
		{"new", "BAD PASSWORD: The password is the same as the old one\n" + end, refused("same", 0, "")},
		{"new", "BAD PASSWORD: The password is too similar to the old one\n" + end, refused("same", 0, "")},
		{"new", "BAD PASSWORD: The password differs with case changes only\n" + end, refused("same", 0, "")},
		{"new", "BAD PASSWORD: The password contains the user name in some form\n" + end, refused("name", 0, "")},
		{"new", "BAD PASSWORD: The password fails the dictionary check - it is based on a dictionary word\n" + end, refused("word", 0, "")},
		{"new", "BAD PASSWORD: The password fails the dictionary check - it is too simplistic/systematic\n" + end, refused("regular", 0, "")},
		{"new", "BAD PASSWORD: The password is a palindrome\n" + end, refused("regular", 0, "")},
		{"new", "BAD PASSWORD: The password contains less than 1 digits\n" + end, refused("kinds", 0, "")},
		{"new", "BAD PASSWORD: The password contains less than 3 character classes\n" + end, refused("kinds", 0, "")},
		{"new", "Password has been already used. Choose another.\n" + end, refused("used", 0, "")},
		{"new", "/usr/share/lib.gz: No such file or directory\nBAD PASSWORD: error \x1b[31mloading\n" + end, refused("other", 0, "error [31mloading")},
		{"new", end, refused("other", 0, "")},
		{"again", "Sorry, passwords do not match.\n" + end, state{Trouble: "differ"}},
		{"again", "Password has been already used. Choose another.\n" + end, refused("used", 0, "")},
		{"again", end, state{Trouble: "unable"}},
	} {
		if got := verdict(one.last, one.said); got != one.want {
			t.Errorf("%s, %q: %+v, not %+v", one.last, one.said, got, one.want)
		}
	}
	if long := reason(strings.Repeat("a", 5000)); len([]rune(long.Detail)) > longestDetail+1 {
		t.Errorf("%d letters", len(long.Detail))
	}
}
