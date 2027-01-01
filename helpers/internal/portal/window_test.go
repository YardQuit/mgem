// SPDX-License-Identifier: GPL-3.0-or-later

package portal

import (
	"context"
	"os"
	"strings"
	"testing"
	"time"
)

// shell is a window that is a shell script.
func shell(t *testing.T, script string) Window {
	t.Setenv("XDG_RUNTIME_DIR", t.TempDir())
	return Window{Command: []string{"sh", "-c", script}, Starting: time.Second, Silence: time.Second, Grace: 300 * time.Millisecond}
}

func TestWhatAWindowSays(t *testing.T) {
	for _, one := range []struct{ what, script, want string }{
		{"the question, after signs of life", `echo 1 >&3; echo 2 >&3; cat /proc/self/fd/4 >&3`, "a question"},
		{"the last answer", `echo '{"say":"one"}' >&3; echo '{"say":"two"}' >&3`, "two"},
		{"nothing", `echo 1 >&3`, ""},
		{"an answer, and then it fails", `echo '{"say":"one"}' >&3; exit 1`, ""},
		{"an answer that is cut off", `printf '{"say":"on' >&3`, ""},
		{"many files", `printf '{"say":"' >&3; head -c 1000000 /dev/zero | tr '\0' a >&3; echo '"}' >&3`, strings.Repeat("a", 1000000)},
		{"too much", `printf '{"say":"' >&3; head -c 9000000 /dev/zero | tr '\0' a >&3; echo '"}' >&3`, ""},
	} {
		w := shell(t, one.script)
		w.Starting, w.Silence = 10*time.Second, 10*time.Second
		var got struct{ Say string }
		err := w.Ask(t.Context(), map[string]string{"say": "a question"}, &got)
		if got.Say != one.want || (err == nil) != (one.want != "") {
			t.Errorf("%s: %.99q, %v", one.what, got.Say, err)
		}
		if left, _ := os.ReadDir(os.Getenv("XDG_RUNTIME_DIR")); len(left) != 0 {
			t.Errorf("%s: %v is left", one.what, left)
		}
	}
}

func TestAWindowThatHangs(t *testing.T) {
	for what, script := range map[string]string{
		"from the start": "sleep 60",
		"after a while":  "echo 1 >&3; sleep 60",
		"and is deaf":    "trap '' TERM; echo 1 >&3; sleep 60; sleep 60",
	} {
		var got struct{}
		began := time.Now()
		err := shell(t, script).Ask(t.Context(), "", &got)
		if err == nil || !strings.Contains(err.Error(), "hangs") || time.Since(began) > 5*time.Second {
			t.Errorf("%s: %v after %v", what, err, time.Since(began))
		}
	}
	// One that gives signs of life is waited for.
	var got struct{ Say string }
	err := shell(t, `for i in 1 2 3 4 5; do echo $i >&3; sleep 0.4; done; echo '{"say":"late"}' >&3`).Ask(t.Context(), "", &got)
	if err != nil || got.Say != "late" {
		t.Errorf("a slow person: %q, %v", got.Say, err)
	}
}

func TestAWindowThatIsNotWanted(t *testing.T) {
	ctx, cancel := context.WithCancel(t.Context())
	time.AfterFunc(200*time.Millisecond, cancel)
	began := time.Now()
	var got struct{}
	if err := shell(t, "echo 1 >&3; sleep 60").Ask(ctx, "", &got); err == nil || time.Since(began) > 900*time.Millisecond {
		t.Errorf("%v after %v", err, time.Since(began))
	}
}
