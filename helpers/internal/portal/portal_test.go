// SPDX-License-Identifier: GPL-3.0-or-later

package portal

import (
	"context"
	"os"
	"path/filepath"
	"reflect"
	"strings"
	"testing"
	"time"

	"mgem/helpers/internal/dbus"
	"mgem/helpers/internal/dbus/bustest"
)

const made = "org.a.Made"

func call(member, signature string) *dbus.Message {
	return &dbus.Message{Type: dbus.MethodCall, Serial: 1, Path: Path, Interface: made, Member: member,
		Signature: signature, Sender: ":1.2"}
}

func TestCallsThatAreNone(t *testing.T) {
	p := &Part{Methods: map[string]Method{"Ask": {Interface: made, Takes: "s"}, "Close": Close,
		"Secret": {Interface: made, Guarded: true}, SessionInterface + ".Close": CloseSession}}
	closing := call("Close", "")
	closing.Path, closing.Interface = "/request/1", requestInterface
	session := call("Close", "")
	session.Path, session.Interface = "/session/1", SessionInterface
	elsewhere, other, unnamed := call("Ask", "s"), call("Ask", "s"), call("Ask", "s")
	elsewhere.Path, other.Interface, unnamed.Interface = "/a", "org.a.B", ""
	for _, one := range []struct {
		call    *dbus.Message
		trusted bool
		want    string
	}{
		{call("Ask", "s"), false, ""}, {unnamed, false, ""}, {elsewhere, true, "UnknownMethod"},
		{other, true, "UnknownMethod"}, {call("Quit", ""), true, "UnknownMethod"},
		{call("Ask", ""), true, "InvalidArgs"}, {call("Ask", "ss"), true, "InvalidArgs"},
		{call("Secret", ""), true, ""}, {call("Secret", ""), false, "AccessDenied"},
		{closing, true, ""}, {closing, false, "AccessDenied"}, {session, true, ""},
		{session, false, "AccessDenied"}, {call("Close", ""), true, "UnknownMethod"},
	} {
		if got, _ := p.wrong(asked{one.call, one.trusted}); got != one.want {
			t.Errorf("%+v: %q, not %q", one.call, got, one.want)
		}
	}
}

// What came before the portal went is taken before that is said.
func TestThePortalGoes(t *testing.T) {
	var got []string
	p := &Part{Methods: map[string]Method{"Ask": {Interface: made}}, Gone: func() { got = append(got, "gone") }}
	p.Take = func(calls []*dbus.Message) {
		for range calls {
			got = append(got, "call")
		}
	}
	p.Other, p.Lost = "org.a.Other", func() { got = append(got, "lost") }
	changed := func(name string) asked {
		return asked{Message: &dbus.Message{Type: dbus.Signal, Body: []any{name, ":1.2", ""}}}
	}
	one := asked{Message: call("Ask", "")}
	p.take([]asked{one, one, changed(frontend), one, changed("org.a.Other")})
	if all := strings.Join(got, " "); all != "call call gone call lost" {
		t.Error(all)
	}
}

func TestEvents(t *testing.T) {
	var got []string
	events := "workspace>>2\nno event\nopenwindow>>a,1,kitty,sh>>x\nclosewindow>>a\n"
	follow(strings.NewReader(events), func(event, about string) { got = append(got, event+" "+about) })
	if all := strings.Join(got, "|"); all != "workspace 2|openwindow a,1,kitty,sh>>x|closewindow a" {
		t.Error(all)
	}
	follow(strings.NewReader(events), nil)
}

func TestTheFacts(t *testing.T) {
	facts := Facts{Interface: made, Values: dbus.Dict{"version": uint32(3)}}
	get := func(path dbus.ObjectPath, member string, arguments ...any) *dbus.Message {
		return facts.answer(&dbus.Message{Type: dbus.MethodCall, Serial: 1, Sender: ":1.2", Path: path, Member: member,
			Body: arguments})
	}
	if got := get(Path, "GetAll", made); !reflect.DeepEqual(got.Body, []any{facts.Values}) {
		t.Errorf("got %+v", got)
	}
	if got := get(Path, "Get", made, "version"); !reflect.DeepEqual(got.Body, []any{Argument("v", []any{"u", Number(3)})}) {
		t.Errorf("got %+v", got)
	}
	for _, got := range []*dbus.Message{get("/a", "GetAll", made), get(Path, "GetAll", "org.a.B")} {
		if !reflect.DeepEqual(got.Body, []any{dbus.Dict{}}) {
			t.Errorf("got %+v", got)
		}
	}
	for _, got := range []*dbus.Message{get(Path, "Get", made, "other"), get(Path, "Get", "org.a.B", "version"),
		get("/a", "Get", made, "version")} {
		if got.Type != dbus.Error {
			t.Errorf("got %+v", got)
		}
	}
}

// A part on a real bus asks another, and is told when that ends.
func TestAsking(t *testing.T) {
	other := bustest.Start(t)
	const name = "org.a.Other"
	if _, err := other.Ask("GetId"); err != nil {
		t.Fatal(err)
	}
	if _, err := other.Request(toBus("RequestName", name, uint32(0))); err != nil {
		t.Fatal(err)
	}
	t.Setenv("HYPRLAND_INSTANCE_SIGNATURE", "")
	begun, lost := make(chan bool, 1), make(chan bool, 1)
	p := &Part{Name: "org.a.Part", Other: name, Begun: func() { begun <- true }, Lost: func() { lost <- true }}
	go p.Run()
	<-begun
	owner, err := p.Owner(t.Context(), name)
	if err != nil {
		t.Fatal(err)
	}
	if _, err := p.Owner(t.Context(), "org.a.Nobody"); err == nil {
		t.Error("a name that nobody has")
	}
	go func() {
		for {
			m, err := other.Read()
			if err != nil {
				return
			}
			switch m.Member {
			case "Say":
				other.Send(m.Reply("so"))
			case "Refuse":
				other.Send(m.Refuse("org.a.Error", "no"))
			}
		}
	}()
	ask := func(ctx context.Context, member string) (*dbus.Message, error) {
		return p.Ask(ctx, &dbus.Message{Destination: owner, Path: Path, Interface: made, Member: member})
	}
	if reply, err := ask(t.Context(), "Say"); err != nil || reply.Body[0] != "so" {
		t.Errorf("%+v, %v", reply, err)
	}
	if reply, err := ask(t.Context(), "Refuse"); err == nil || reply == nil {
		t.Errorf("%+v, %v", reply, err)
	}
	soon, cancel := context.WithTimeout(t.Context(), 200*time.Millisecond)
	defer cancel()
	if reply, err := ask(soon, "Nothing"); err == nil || reply != nil {
		t.Errorf("%+v, %v", reply, err)
	}
	p.asking.Lock()
	if len(p.answers) != 0 {
		t.Errorf("it still waits for %v", p.answers)
	}
	p.asking.Unlock()
	other.Close()
	select {
	case <-lost:
	case <-time.After(5 * time.Second):
		t.Error("the end of the other is not told")
	}
}

func TestWhatHyprlandAnswers(t *testing.T) {
	folder := t.TempDir()
	t.Setenv("PATH", folder+":"+os.Getenv("PATH"))
	for script, want := range map[string]int{`echo '[{"pid": 7}]'`: 7, "echo unknown request": 0, `echo '[{"pid": 7}]'; exit 1`: 0} {
		if err := os.WriteFile(filepath.Join(folder, "hyprctl"), []byte("#!/bin/sh\n"+script+"\n"), 0o755); err != nil {
			t.Fatal(err)
		}
		var open []struct{ Pid int }
		err := AskHyprland(&open, "-j", "clients")
		if (err == nil) != (want != 0) || err == nil && open[0].Pid != want {
			t.Errorf("%s: %+v, %v", script, open, err)
		}
	}
}

func TestWhatAProgramIsCalled(t *testing.T) {
	for id, want := range map[string]string{
		"org.a.B-c_1": "org.a.B-c_1", "": "A program", "a b": "A program", "a\nb": "A program",
		"<b>": "A program", "a\u202eb": "A program", "%1": "A program", strings.Repeat("a", 256): "A program",
	} {
		if got := Called(id); got != want {
			t.Errorf("%q is called %q", id, got)
		}
	}
}
