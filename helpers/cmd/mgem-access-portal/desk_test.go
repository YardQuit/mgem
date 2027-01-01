// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"context"
	"encoding/json"
	"errors"
	"reflect"
	"strconv"
	"strings"
	"testing"
	"time"

	"mgem/helpers/internal/dbus"
	"mgem/helpers/internal/dbus/bustest"
	"mgem/helpers/internal/portal"
)

const app = "org.a.B"

// put is a question that a made-up window shows, and how it is told what comes of it.
type put struct {
	question
	given chan<- answer
}

// made is a desk with a made-up window, clock and bus.
type made struct {
	*desk
	t     *testing.T
	bus   *dbus.Conn
	shown chan put
	sent  chan *dbus.Message
	clock time.Time
	// waits are the times that it was to go on after, and later is what it does then.
	waits []time.Duration
	later func()
}

func newMade(t *testing.T) *made {
	t.Helper()
	d := &made{t: t, bus: bustest.Start(t), shown: make(chan put, 10), sent: make(chan *dbus.Message, 50), clock: time.Unix(1e9, 0)}
	d.desk = newDesk(func(m *dbus.Message) { d.sent <- m })
	d.Now = func() time.Time { return d.clock }
	d.After = func(wait time.Duration, run func()) { d.waits, d.later = append(d.waits, wait), run }
	d.show = func(ctx context.Context, q question) (answer, error) {
		given := make(chan answer, 1)
		d.shown <- put{q, given}
		select {
		case one := <-given:
			if one.Answer == "fault" {
				return answer{}, errors.New("a fault")
			}
			return one, nil
		case <-ctx.Done():
			return answer{}, ctx.Err()
		}
	}
	return d
}

// arrived sends a call over the bus and returns it as it comes, for which Plain can be asked.
func arrived(t *testing.T, bus *dbus.Conn, body []any) *dbus.Message {
	t.Helper()
	const name = "org.mgem.Test"
	if _, err := bus.Request(&dbus.Message{Destination: dbus.Bus, Path: "/org/freedesktop/DBus", Interface: dbus.Bus,
		Member: "RequestName", Body: []any{name, uint32(0)}}); err != nil {
		t.Fatal(err)
	}
	if err := bus.Send(&dbus.Message{Type: dbus.MethodCall, Destination: name, Path: portal.Path, Interface: interfaceName,
		Member: "AccessDialog", Body: body}); err != nil {
		t.Fatal(err)
	}
	for {
		if m, err := bus.Read(); err != nil {
			t.Fatal(err)
		} else if m.Type == dbus.MethodCall {
			return m
		}
	}
}

// asking is a call for a question of a program, as it comes from the bus.
func (d *made) asking(id string, options dbus.Dict, words ...string) *dbus.Message {
	d.t.Helper()
	words = append(words, "Allow?", "It wants to", "")[:3]
	return arrived(d.t, d.bus, []any{dbus.ObjectPath("/request/" + strconv.Itoa(len(id))), id,
		"wayland:a", words[0], words[1], words[2], options})
}

func closing(id string) *dbus.Message {
	return &dbus.Message{Type: dbus.MethodCall, Serial: 2, Sender: ":1.2", Member: "Close",
		Path: dbus.ObjectPath("/request/" + strconv.Itoa(len(id)))}
}

// wait lets time go by and then has the desk look again, as its timer would.
func (d *made) wait(time time.Duration) {
	d.showing()
	d.clock = d.clock.Add(time)
	if d.later != nil {
		d.later()
	}
}

// showing reports whether a question is there.
func (d *made) showing() bool {
	shown, _ := d.Waiting()
	return shown
}

// answers checks what the next answer is: the number for the portal, or "refused".
func (d *made) answers(want string) *dbus.Message {
	d.t.Helper()
	select {
	case m := <-d.sent:
		// It is sent before the desk goes on to the next.
		d.showing()
		got := "refused"
		if m.Type == dbus.MethodReturn && len(m.Body) > 0 {
			got = strconv.Itoa(int(m.Body[0].(uint32)))
		} else if m.Type == dbus.MethodReturn {
			got = "done"
		}
		if got != want {
			d.t.Fatalf("got %s, %+v, not %s", got, m, want)
		}
		return m
	case <-time.After(5 * time.Second):
		d.t.Fatal("no answer")
		return nil
	}
}

// question returns the one that is shown next.
func (d *made) question() put {
	d.t.Helper()
	select {
	case one := <-d.shown:
		return one
	case <-time.After(5 * time.Second):
		d.t.Fatal("no question")
		return put{}
	}
}

func (d *made) nothingShown(when string) {
	d.t.Helper()
	time.Sleep(20 * time.Millisecond)
	if len(d.shown) > 0 {
		d.t.Fatalf("a question %s: %+v", when, <-d.shown)
	}
}

// Only the two buttons are answers that the portal keeps.
func TestTheAnswers(t *testing.T) {
	for given, want := range map[string]string{"allow": "0", "deny": "1", "left": "refused", "closed": "refused",
		"": "refused", "fault": "refused"} {
		d := newMade(t)
		d.take(d.asking(app, nil))
		d.question().given <- answer{Answer: given}
		if got := d.answers(want); want != "refused" && !reflect.DeepEqual(got.Body[1], dbus.Dict{}) {
			t.Errorf("%s: %+v", given, got)
		}
	}
}

func TestTheChoices(t *testing.T) {
	d := newMade(t)
	choices, err := dbus.Arguments("a(ssa(ss)s)", []any{[]any{
		[]any{"size\n", "The <b>size</b>\n", []any{[]any{"s", "Small"}, []any{"l", "Large\u202e"}}, "l"},
		[]any{"again", "Always", []any{}, "true"}, []any{"other", "Other", []any{}, ""},
	}})
	if err != nil {
		t.Fatal(err)
	}
	options := dbus.Dict{"choices": choices[0]}
	d.take(d.asking(app, options))
	one := d.question()
	text, _ := json.Marshal(one.Choices)
	if want := `[{"label":"The \u003cb\u003esize\u003c/b\u003e","options":["Small","Large"],"chosen":1},` +
		`{"label":"Always","options":[],"chosen":1},{"label":"Other","options":[],"chosen":0}]`; string(text) != want {
		t.Errorf("got %s", text)
	}
	one.given <- answer{Answer: "allow", Chosen: []int{0, 0, 1}}
	got := arrived(t, d.bus, d.answers("0").Body)
	values, err := got.Plain()
	if text, _ := json.Marshal(values); err != nil ||
		string(text) != `[0,{"choices":[["size\n","s"],["again","false"],["other","true"]]}]` {
		t.Errorf("got %s, %v", text, err)
	}
	for _, chosen := range [][]int{nil, {0, 0}, {0, 0, 2}, {-1, 0, 0}, {2, 0, 0}} {
		d.take(d.asking(app, options))
		d.question().given <- answer{Answer: "allow", Chosen: chosen}
		d.answers("refused")
		d.clock = d.clock.Add(time.Hour)
	}
	many, _ := dbus.Arguments("a(ssa(ss)s)", []any{slicesOf(mostChoices+1, []any{"a", "A", []any{}, ""})})
	long, _ := dbus.Arguments("a(ssa(ss)s)", []any{[]any{[]any{"a", "A", slicesOf(mostOptions+1, []any{"b", "B"}), ""}}})
	for _, wrong := range []any{many[0], long[0], "text", uint32(1)} {
		d.take(d.asking(app, dbus.Dict{"choices": wrong}))
		d.answers("refused")
	}
	d.nothingShown("with choices that cannot be shown")
}

func slicesOf(count int, one any) []any {
	var all []any
	for range count {
		all = append(all, one)
	}
	return all
}

// What is sent is cut to a length and to one paragraph, and has nothing that cannot be seen.
func TestTheWords(t *testing.T) {
	d := newMade(t)
	q, err := read(d.asking(app, dbus.Dict{"deny_label": "Don't\nallow", "grant_label": strings.Repeat("a", 100), "modal": false},
		"Allow A\n\nThe desktop asks:\u202e B?", "<b>"+strings.Repeat("x", 9000), "\x1b[1m\u200b"))
	if err != nil {
		t.Fatal(err)
	}
	if q.Title != "Allow A The desktop asks: B?" || len([]rune(q.Subtitle)) != longestText || !strings.HasPrefix(q.Subtitle, "<b>x") ||
		q.Body != "[1m" || q.Deny != "Don't allow" || len([]rune(q.Allow)) != longestName || q.Over || q.Asker != app {
		t.Errorf("got %+v", q)
	}
	for _, id := range []string{"org.a\u202e.B", "a b"} {
		d.take(d.asking(id, nil))
		d.answers("refused")
	}
	d.nothingShown("of an ID that cannot be shown")
	for _, id := range []string{"", "org.a.B"} {
		q, err := read(d.asking(id, nil))
		if err != nil || q.Asker != id || !q.Over || q.Deny != "Deny" || q.Allow != "Allow" {
			t.Errorf("%q: %+v", id, q)
		}
	}
}

// One program that asks all the time is shown less and less often, and keeps no other from its turn.
func TestAFlood(t *testing.T) {
	d := newMade(t)
	var times []int
	began := d.clock
	for d.clock.Sub(began) < 20*time.Minute {
		d.take(d.asking(app, nil))
		if d.showing() {
			one := d.question()
			times = append(times, int(d.clock.Sub(began).Seconds()))
			one.given <- answer{Answer: "left"}
			d.answers("refused")
		}
		for len(d.sent) > 0 {
			d.answers("refused")
		}
		d.wait(500 * time.Millisecond)
	}
	if want := []int{0, 1, 5, 21, 85, 341, 641, 941}; !reflect.DeepEqual(times, want) {
		t.Errorf("questions after %v seconds, not %v", times, want)
	}
	// Another one waits half a minute at the most, and is not refused.
	d.clock = began.Add(941 * time.Second)
	d.take(d.asking("org.a.Other", nil))
	d.wait(portal.LongestRest)
	if one := d.question(); one.Asker != "org.a.Other" {
		t.Errorf("got %+v", one)
	}
}

// Programs take turns, whoever asks most.
func TestTurns(t *testing.T) {
	d := newMade(t)
	d.take(d.asking("a", nil))
	first := d.question()
	d.take(d.asking("a", nil))
	d.take(d.asking("a", nil))
	d.answers("refused")
	d.take(d.asking("bb", nil))
	d.nothingShown("beside the first")
	first.given <- answer{Answer: "allow"}
	d.answers("0")
	second := d.question()
	d.take(d.asking("a", nil))
	second.given <- answer{Answer: "allow"}
	d.answers("0")
	if one := d.question(); one.Asker != "bb" {
		t.Errorf("it is the turn of %q", one.Asker)
	} else {
		one.given <- answer{Answer: "allow"}
	}
	d.answers("0")
	if one := d.question(); one.Asker != "a" {
		t.Errorf("it is the turn of %q", one.Asker)
	}
	for i := range portal.MostQuestions {
		d.take(d.asking(strings.Repeat("c", i+1), nil))
	}
	d.take(d.asking("many", nil))
	d.answers("refused")
}

// One that waits itself has its own pause too, and the others do not wait for that.
func TestOneThatWaitsWithAPause(t *testing.T) {
	d := newMade(t)
	for range 3 {
		d.take(d.asking("a", nil))
		d.question().given <- answer{Answer: "deny"}
		d.answers("1")
		d.wait(17 * time.Second)
	}
	d.take(d.asking("a", nil))
	one := d.question()
	d.take(d.asking("a", nil))
	d.take(d.asking("bb", nil))
	one.given <- answer{Answer: "left"}
	d.answers("refused")
	d.wait(portal.LongestRest)
	if one := d.question(); one.Asker != "bb" {
		t.Errorf("it is the turn of %q", one.Asker)
	} else {
		one.given <- answer{Answer: "allow"}
	}
	d.answers("0")
	d.nothingShown("of one that has a pause")
	if left := d.waits[len(d.waits)-1]; left != 64*time.Second-portal.LongestRest {
		t.Errorf("it waits %v", left)
	}
	d.wait(time.Minute)
	d.question()
}

func TestTakenBack(t *testing.T) {
	d := newMade(t)
	d.take(closing(app))
	d.answers("refused")
	d.take(d.asking("a", nil))
	d.question()
	d.take(d.asking("bb", nil))
	d.take(closing("bb"))
	d.answers("refused")
	d.answers("done")
	d.take(closing("a"))
	d.answers("refused")
	d.answers("done")
	d.nothingShown("that was taken back")
	// One that asks and takes it back over and over is held too.
	d.take(d.asking("a", nil))
	d.answers("refused")
	d.clock = d.clock.Add(time.Hour)
	d.take(d.asking("a", nil))
	d.question()
	d.take(d.asking("bb", nil))
	d.Drop()
	d.answers("refused")
	d.answers("refused")
	d.End()
	d.take(d.asking("ccc", nil))
	d.answers("refused")
	d.nothingShown("after the end")
}

// Programs with many IDs fill all places again and again, and another one gets its question all the same.
func TestManyIDs(t *testing.T) {
	d := newMade(t)
	ids := []string{"a", "bb", "ccc", "dddd", "eeeee", "ffffff"}
	flood := func() {
		for _, id := range ids {
			d.take(d.asking(id, nil))
		}
		for len(d.sent) > 0 {
			d.answers("refused")
		}
	}
	// Each of them has come to nothing once.
	for range 2 * len(ids) {
		flood()
		d.wait(portal.LongestPause)
		if d.showing() {
			d.question().given <- answer{Answer: "left"}
			d.answers("refused")
		}
	}
	flood()
	d.wait(portal.LongestPause)
	flood()
	if _, ids := d.Waiting(); len(ids) != portal.MostQuestions {
		t.Fatalf("%q wait", ids)
	}
	d.take(d.asking(app, nil))
	d.answers("refused")
	if _, ids := d.Waiting(); ids[len(ids)-1] != app {
		t.Fatalf("%q wait", ids)
	}
	// One that has come to nothing takes no place, and neither does a new one from those that are as new.
	d.take(d.asking(ids[0], nil))
	d.answers("refused")
	for range 2 * len(ids) {
		one := d.question()
		if one.Asker == app {
			return
		}
		one.given <- answer{Answer: "left"}
		d.answers("refused")
		d.wait(portal.LongestRest)
	}
	t.Error("it got no question")
}
