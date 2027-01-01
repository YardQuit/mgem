// SPDX-License-Identifier: GPL-3.0-or-later

package portal

import (
	"context"
	"errors"
	"fmt"
	"os"
	"slices"
	"sync"
	"time"

	"mgem/helpers/internal/dbus"
)

// MostQuestions is how many questions wait for the one that is shown. The portal has a thread for each.
const MostQuestions = 4

// How long a program may be kept from asking again when its questions come to nothing, and how long it
// is at most until the next question of another is shown, which waits meanwhile.
const (
	LongestPause = 5 * time.Minute
	LongestRest  = 30 * time.Second
)

// Queue puts the questions of programs to the person, one at a time and in the order that they came. Of each program
// only one waits, so that the others get their turn however often it asks.
type Queue struct {
	// Now and After are the clock. A test has its own.
	Now   func() time.Time
	After func(time.Duration, func())

	send func(*dbus.Message)
	lock sync.Mutex
	// current is the question that is shown, or nil.
	current *Question
	waiting []*Question
	// pauses has, by their IDs, the programs whose last questions came to nothing. rest is between the
	// questions of all.
	pauses map[string]*Pause
	rest   Pause
	// over is whether this program ends, so that nothing more is shown.
	over bool
}

// Question is a call that waits for the person's answer.
type Question struct {
	// Call has the handle first, by which the portal takes it back, and ID is the program's.
	Call *dbus.Message
	ID   string
	// Put asks the person. It returns the answer to the call and whether the person has granted what was asked, or an
	// error, which the portal does not keep. It returns soon when ctx ends.
	Put func(ctx context.Context) (reply *dbus.Message, granted bool, err error)

	// cancel ends the question, and ended is closed when nothing is left of it.
	cancel context.CancelFunc
	ended  chan struct{}
}

func (r *Question) handle() dbus.ObjectPath { return r.Call.Body[0].(dbus.ObjectPath) }

// NewQueue returns a queue that answers the calls with send.
func NewQueue(send func(*dbus.Message)) *Queue {
	return &Queue{send: send, Now: time.Now, After: func(wait time.Duration, run func()) { time.AfterFunc(wait, run) },
		pauses: map[string]*Pause{}, rest: Pause{Longest: LongestRest}}
}

var (
	errSame  = errors.New("another question of it waits already")
	errPause = errors.New("its last question has come to nothing just now")
	errFull  = errors.New("too many questions wait")
	errOver  = errors.New("this program ends")
	errTaken = errors.New("it was taken back")
)

// Add puts a question with those that wait, or refuses it at once.
func (q *Queue) Add(r *Question) {
	q.lock.Lock()
	defer q.lock.Unlock()
	r.ended = make(chan struct{})
	same := func(other *Question) bool { return other.ID == r.ID }
	var err error
	switch {
	case q.over:
		err = errOver
	case slices.ContainsFunc(q.waiting, same):
		err = errSame
	case q.held(r.ID) > 0:
		err = errPause
	case len(q.waiting) == MostQuestions && !q.makeRoom(r.ID):
		err = errFull
	}
	if err != nil {
		q.refuse(r, err)
		return
	}
	q.waiting = append(q.waiting, r)
	q.next()
}

// Waiting returns whether a question is shown, and the IDs of the programs whose questions wait.
func (q *Queue) Waiting() (shown bool, ids []string) {
	q.lock.Lock()
	defer q.lock.Unlock()
	for _, r := range q.waiting {
		ids = append(ids, r.ID)
	}
	return q.current != nil, ids
}

// makeRoom takes the newest question away whose program has had one that came to nothing, for a program of which that
// is not so. Otherwise a few IDs that ask all the time would keep out all others. It reports whether there was one.
func (q *Queue) makeRoom(id string) bool {
	if q.pauses[id] != nil {
		return false
	}
	for at := len(q.waiting) - 1; at >= 0; at-- {
		if q.pauses[q.waiting[at].ID] != nil {
			q.refuse(q.waiting[at], errFull)
			q.waiting = slices.Delete(q.waiting, at, at+1)
			return true
		}
	}
	return false
}

// refuse tells that there is no answer, which the portal does not keep.
func (q *Queue) refuse(r *Question, err error) {
	q.send(Refuse(r.Call, r.ID, err))
	close(r.ended)
}

// Refuse returns the answer to a call of the program with an ID that says that it has failed, and logs why.
func Refuse(m *dbus.Message, id string, err error) *dbus.Message {
	fmt.Fprintf(os.Stderr, "the question of %q: %v\n", id, err)
	return m.Refuse("org.freedesktop.DBus.Error.Failed", err.Error())
}

// held returns how long a program is kept from asking still, or 0.
func (q *Queue) held(id string) time.Duration {
	if pause := q.pauses[id]; pause != nil {
		return pause.Left(q.Now())
	}
	return 0
}

// next shows the question that has waited longest, unless there is one or it is too soon for all of them.
func (q *Queue) next() {
	if q.current != nil || len(q.waiting) == 0 {
		return
	}
	soonest, at := time.Duration(-1), 0
	for i, r := range q.waiting {
		if left := max(q.rest.Left(q.Now()), q.held(r.ID)); soonest < 0 || left < soonest {
			soonest, at = left, i
		}
	}
	if soonest > 0 {
		q.After(soonest, func() {
			q.lock.Lock()
			defer q.lock.Unlock()
			q.next()
		})
		return
	}
	r := q.waiting[at]
	q.waiting = slices.Delete(q.waiting, at, at+1)
	ctx, cancel := context.WithCancel(context.Background())
	r.cancel = cancel
	q.current = r
	go func() {
		defer cancel()
		reply, granted, err := r.Put(ctx)
		q.finish(ctx, r, reply, granted, err)
	}()
}

// finish answers a call with what came of its question.
func (q *Queue) finish(ctx context.Context, r *Question, reply *dbus.Message, granted bool, err error) {
	q.lock.Lock()
	defer q.lock.Unlock()
	if ctx.Err() != nil {
		// Also when the answer was there just before.
		err = errTaken
	}
	if err != nil || !granted {
		q.lengthen(r.ID)
	}
	q.current = nil
	if err != nil {
		q.refuse(r, err)
	} else {
		q.send(reply)
		close(r.ended)
	}
	q.next()
}

// lengthen begins the pauses after a question that came to nothing.
func (q *Queue) lengthen(id string) {
	now := q.Now()
	for other, pause := range q.pauses {
		if pause.Over(now) {
			delete(q.pauses, other)
		}
	}
	if q.pauses[id] == nil {
		q.pauses[id] = &Pause{Longest: LongestPause}
	}
	q.pauses[id].Lengthen(now)
	q.rest.Lengthen(now)
}

// TakeBack ends the question with a handle, and returns what is closed once nothing is left of it, or nil where there
// is no such question.
func (q *Queue) TakeBack(handle dbus.ObjectPath) <-chan struct{} {
	q.lock.Lock()
	defer q.lock.Unlock()
	if r := q.current; r != nil && r.handle() == handle {
		r.cancel()
		return r.ended
	}
	at := slices.IndexFunc(q.waiting, func(r *Question) bool { return r.handle() == handle })
	if at < 0 {
		return nil
	}
	r := q.waiting[at]
	q.refuse(r, errTaken)
	q.waiting = slices.Delete(q.waiting, at, at+1)
	return r.ended
}

// Close answers a call of Close: it takes back the question that is called, and answers once nothing is left of it.
func (q *Queue) Close(m *dbus.Message) {
	ended := q.TakeBack(m.Path)
	if ended == nil {
		q.send(m.Refuse("org.freedesktop.DBus.Error.UnknownObject", "No such request"))
		return
	}
	go func() {
		<-ended
		q.send(m.Reply())
	}()
}

// Drop ends all questions, as when nobody waits for them any longer.
func (q *Queue) Drop() {
	q.lock.Lock()
	defer q.lock.Unlock()
	q.dropAll()
}

func (q *Queue) dropAll() {
	for _, r := range q.waiting {
		q.refuse(r, errTaken)
	}
	q.waiting = nil
	if q.current != nil {
		q.current.cancel()
	}
}

// End ends all questions. None is shown after it.
func (q *Queue) End() {
	q.lock.Lock()
	q.over = true
	q.dropAll()
	r := q.current
	q.lock.Unlock()
	if r != nil {
		<-r.ended
	}
}
