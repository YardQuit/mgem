// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"bytes"
	"reflect"
	"strings"
	"testing"

	"mgem/helpers/internal/dbus"
)

func TestAnswer(t *testing.T) {
	a := answer{room: make([]byte, maxAnswer+1)}
	for _, one := range []struct {
		text string
		fits bool
	}{{"open sesame", true}, {"", true}, {strings.Repeat("x", maxAnswer), true}, {strings.Repeat("x", maxAnswer+1), false}, {"b", true}} {
		want := ""
		if one.fits {
			want = one.text + "\n"
		}
		if fits := a.put([]byte(one.text)); fits != one.fits || string(a.line()) != want {
			t.Errorf("%d letters: %v, %q", len(one.text), fits, a.line())
		}
	}
	a.wipe()
	if len(a.line()) != 0 || !bytes.Equal(a.room, make([]byte, maxAnswer+1)) {
		t.Error("something was left")
	}
}

func TestUnescaped(t *testing.T) {
	for text, want := range map[string]string{
		"Password: ":           "Password: ",
		`\303\245 \"a\" \\ \n`: "å \"a\" \\ \n",
		`\b\f\r\t\v`:           "\b\f\r\t\v",
		`\1a\12x\0123`:         "\x01a\nx\n3",
		`\8\q\`:                `8q\`,
		`\377`:                 "\uFFFD",
		`\777`:                 "\uFFFD",
		"\xff":                 "\uFFFD",
		"":                     "",
	} {
		if got := unescaped(text); got != want {
			t.Errorf("%s: %q, not %q", text, got, want)
		}
	}
}

func FuzzUnescaped(f *testing.F) {
	f.Add(`\303\245 \"a\" \\ \n\`)
	f.Fuzz(func(t *testing.T, text string) {
		if plain := unescaped(text); len(plain) > 3*len(text) {
			t.Errorf("%q became %q", text, plain)
		}
	})
}

func TestNamed(t *testing.T) {
	known := "ann:x:1000:1000:Ann Example,Room 1,,:/home/ann:/bin/bash\n" +
		"broken\n:x:7\n" +
		"root:x:0:0::/root:/bin/bash\ntoor:x:0:0:Another:/root:/bin/sh\n"
	want := []account{{0, "root", "root"}, {5, "", "5"}, {1000, "ann", "Ann Example"}}
	if got := named([]uint32{0, 5, 1000}, known); !reflect.DeepEqual(got, want) {
		t.Errorf("%+v", got)
	}
}

func TestNamedUnpiled(t *testing.T) {
	known := "anna:x:1000:1000:A" + strings.Repeat("\u0301", 40) + ",,,:/home/anna:/bin/bash\n"
	if got := named([]uint32{1000}, known)[0].shown; got != "A"+strings.Repeat("\u0301", 4)+"\ufffd" {
		t.Errorf("%+q", got)
	}
}

func TestUnpiled(t *testing.T) {
	for text, want := range map[string]string{
		"Zoe\u0308 \u0e01\u0e35\u0e48":                "Zoe\u0308 \u0e01\u0e35\u0e48",
		"a" + strings.Repeat("\u0301", 50) + "b":      "a" + strings.Repeat("\u0301", 4) + "\ufffdb",
		"a" + strings.Repeat("\u0301\u200d", 9) + "b": "a\u0301\u200d\u0301\u200d\ufffdb",
		"\u20dd\u20dd\u20dd\u20dd\u20dd a\u0301":      "\u20dd\u20dd\u20dd\u20dd\ufffd a\u0301",
	} {
		if got := unpiled(text); got != want {
			t.Errorf("%+q became %+q", text, got)
		}
	}
}

func TestShortened(t *testing.T) {
	just := strings.Repeat("å", maxText)
	if shortened(just) != just || shortened(just+"b") != just+"…" {
		t.Error("cut at another place")
	}
}

// The arguments of a message are read only when it is from the one who may send it.
func TestWants(t *testing.T) {
	begin := dbus.Message{Type: dbus.MethodCall, Path: agentPath, Interface: agentInterface, Member: "BeginAuthentication",
		Signature: "sssa{ss}sa(sa{sv})", Sender: ":1.5"}
	gone := dbus.Message{Type: dbus.Signal, Path: "/org/freedesktop/DBus", Interface: dbus.Bus, Member: "NameOwnerChanged",
		Signature: "sss", Sender: dbus.Bus}
	for name, one := range map[string]struct {
		message dbus.Message
		change  func(*dbus.Message)
		want    bool
	}{
		"polkit":                  {begin, func(*dbus.Message) {}, true},
		"a stranger":              {begin, func(m *dbus.Message) { m.Sender = ":1.6" }, false},
		"nobody":                  {begin, func(m *dbus.Message) { m.Sender = "" }, false},
		"another object":          {begin, func(m *dbus.Message) { m.Path = "/" }, false},
		"another interface":       {begin, func(m *dbus.Message) { m.Interface = "" }, false},
		"another method":          {begin, func(m *dbus.Message) { m.Member, m.Signature = "Allow", "" }, false},
		"other arguments":         {begin, func(m *dbus.Message) { m.Signature = "s" }, false},
		"the bus":                 {gone, func(*dbus.Message) {}, true},
		"one who claims to be it": {gone, func(m *dbus.Message) { m.Sender = ":1.5" }, false},
		"another signal":          {gone, func(m *dbus.Message) { m.Member = "NameLost" }, false},
	} {
		a := newAgent(nil, nil, nil)
		a.polkit.Store(":1.5")
		one.change(&one.message)
		if got := a.wants(&one.message); got != one.want {
			t.Errorf("%s: %v", name, got)
		}
	}
	// While there is no polkit nobody may ask, one without a name either.
	begin.Sender = ""
	if newAgent(nil, nil, nil).wants(&begin) {
		t.Error("one without a name was taken for a polkit that there is not")
	}
}
