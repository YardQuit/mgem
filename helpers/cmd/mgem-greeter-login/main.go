// SPDX-License-Identifier: GPL-3.0-or-later

// Command mgem-greeter-login logs a person in for the window of the login screen, by greetd, which asks
// PAM and starts the session. Its argument is the folder where it keeps who was chosen last. With --shells it only
// prints, for an administrator, who cannot log in for a shell that is not in /etc/shells.
//
// Whenever something changes it prints a line with a JSON object:
//
//	people    who can be chosen, each with an "id" and a "name", which is the full name
//	colours   the colours of those people who have handed them over, each with the "id", and the "numbers" as
//	          qml/Mgem/Settings/LoginColours.js reads them
//	sessions  the desktops, each with an "id" and a "name"
//	person    the id of who logged in last, or 0
//	session   the id of the desktop that was chosen last, or of the one to begin with
//	checking  whether a password is being checked
//	waiting   whether a check was given up that has not ended yet. No other can begin before
//	trouble   why the last one led to nothing: "refused", "slow" when it took too long, "greetd" when that does not
//	          answer, "session" when the desktop could not be started, or empty
//	started   whether the session begins as soon as the login screen has ended
//
// Once, somewhat after the first of these, comes a line with "faces" alone: the pictures of those people who have one,
// each with the "id", and the "drawing" and "picture" of package face.
//
// Each line of its input is an object with an "answer", which is the password, the "session", and either
// "person" with an id or "login" with a login name that was typed. One with "stop" true gives up the check that is
// under way. The program ends with its input, but not before greetd has answered what it was asked.
//
// Nobody is to find out here which accounts there are. Login names are never printed, not even to the window, and
// every login that is refused is told in the same way and after the same time, whatever the reason was. Pictures and
// colours are read only of those who can be chosen, before anything is typed, and never for a login name.
//
// What is typed is only ever in the rooms of internal/typed, from the input to greetd.
package main

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"os"
	"os/signal"
	"path/filepath"
	"sync"
	"syscall"
	"time"

	"mgem/helpers/internal/face"
	"mgem/helpers/internal/lines"
	"mgem/helpers/internal/typed"
	"mgem/helpers/internal/whole"
)

const (
	// maxLine is how long a line of the input may be. A letter takes up to six bytes in JSON.
	maxLine = 16 << 10
	// maxKept is how large the file with the last choice may be.
	maxKept = 4 << 10
	// refusalStep is when a refusal is told: so long after Return, or a multiple of it. PAM's own pause after a wrong
	// password is anything from one to three seconds, and shorter where it has stopped looking at the password.
	refusalStep = 4 * time.Second
	// checkTime is how long one check may take. A server for accounts can be slow, but one that hangs is not waited for.
	checkTime = 30 * time.Second
)

func main() {
	if len(os.Args) != 2 {
		fmt.Fprintln(os.Stderr, "usage: mgem-greeter-login FOLDER | --shells")
		os.Exit(2)
	}
	if os.Args[1] == "--shells" {
		for _, line := range system().unlisted() {
			fmt.Println(line)
		}
		return
	}
	if err := run(os.Stdin, os.Stdout, os.Args[1]); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}

func run(in io.Reader, out io.Writer, folder string) error {
	// A window that has crashed takes nothing any longer, and a check still has to be seen to its end.
	signal.Ignore(syscall.SIGPIPE)
	if err := typed.CloseMemory(); err != nil {
		return err
	}
	line, err := typed.NewRoom(maxLine)
	if err != nil {
		return err
	}
	message, err := typed.NewRoom(maxMessage)
	if err != nil {
		return err
	}
	answer, err := typed.NewRoom(maxLine)
	if err != nil {
		return err
	}
	people, err := system().people()
	if err != nil {
		// Everyone can still type a login name.
		fmt.Fprintln(os.Stderr, "The system does not say who can log in:", err)
	}
	theirs, err := colours(people, coloursTime)
	if err != nil {
		fmt.Fprintln(os.Stderr, "Not all colours are known:", err)
	}
	d := desk{people: people, colours: theirs, sessions: sessions(sessionFolders), kept: filepath.Join(folder, "last.json"),
		greetd: greetd{path: os.Getenv("GREETD_SOCK"), message: message, step: refusalStep},
		answer: answer, patience: checkTime, out: json.NewEncoder(lines.Unblocked(out))}
	d.serve(in, line, face.Of)
	return nil
}

// desk is what the window shows, and what it can ask for.
type desk struct {
	people   []account
	colours  []coloured
	sessions []session
	// kept is the file with who and what was chosen last.
	kept   string
	greetd greetd
	// answer is the room for the password of the check that is under way, and patience how long that may take.
	answer   []byte
	patience time.Duration
	checks   sync.WaitGroup

	// turn is held by whoever reads or changes what follows.
	turn sync.Mutex
	// giveUp ends the check that is under way, and is nil when there is none. gone says that the window is.
	giveUp context.CancelFunc
	gone   bool
	out    *json.Encoder
	state  state
}

type choice struct {
	ID   any    `json:"id"`
	Name string `json:"name"`
}

type shownFace struct {
	ID int `json:"id"`
	face.Face
}

type state struct {
	People   []choice   `json:"people"`
	Colours  []coloured `json:"colours"`
	Sessions []choice   `json:"sessions"`
	Person   int        `json:"person"`
	Session  string     `json:"session"`
	Checking bool       `json:"checking"`
	Waiting  bool       `json:"waiting"`
	Trouble  string     `json:"trouble"`
	Started  bool       `json:"started"`
}

// last is what is kept from one login to the next. The person is the number of the account, never its name.
type last struct {
	Person  uint32 `json:"person"`
	Session string `json:"session"`
}

// begin says who and what there is to choose.
func (d *desk) begin() {
	d.state = state{People: []choice{}, Colours: d.colours, Sessions: []choice{}}
	var before last
	// Whatever is there, the login screen comes.
	data, err := whole.Read(d.kept, maxKept)
	if err == nil {
		err = json.Unmarshal(data, &before)
	}
	if err != nil {
		if !errors.Is(err, os.ErrNotExist) {
			fmt.Fprintln(os.Stderr, "The last choice is not known:", err)
		}
		before = last{}
	}
	for at, one := range d.people {
		d.state.People = append(d.state.People, choice{at + 1, one.shown})
		if one.uid == before.Person {
			d.state.Person = at + 1
		}
	}
	for _, one := range d.sessions {
		d.state.Sessions = append(d.state.Sessions, choice{one.id, one.name})
	}
	d.state.Session = firstSession(d.sessions, before.Session)
	d.show()
}

// serve does what the window says, in lines that fit the room, until it is gone. "of" reads a picture by a login name.
func (d *desk) serve(in io.Reader, room []byte, of func(login string) (face.Face, error)) {
	d.begin()
	// A slow disk does not keep the login screen waiting.
	go d.showFaces(of)
	typed.Listen(in, room, d.told)
	d.end()
}

// showFaces sends the pictures of the people who can be chosen, which "of" reads by their login names.
func (d *desk) showFaces(of func(login string) (face.Face, error)) {
	found := []shownFace{}
	for at, one := range d.people {
		its, err := of(one.name)
		if err == nil {
			found = append(found, shownFace{at + 1, its})
		} else if !errors.Is(err, os.ErrNotExist) {
			// The error has the login name in it.
			fmt.Fprintf(os.Stderr, "The picture of the account with the number %d cannot be shown\n", one.uid)
		}
	}
	d.turn.Lock()
	defer d.turn.Unlock()
	if !d.gone {
		d.out.Encode(map[string]any{"faces": found})
	}
}

func (d *desk) show() {
	if !d.gone {
		d.out.Encode(d.state)
	}
}

// told takes a line of the window, which is wiped when this returns.
func (d *desk) told(line []byte) {
	said, ok := typed.Fields(line)
	if !ok {
		return
	}
	d.turn.Lock()
	defer d.turn.Unlock()
	if d.giveUp != nil {
		if said["stop"] == true {
			d.giveUp()
		}
		return
	}
	answer, given := said["answer"].([]byte)
	name, person := d.asked(said)
	if !given || name == "" || d.state.Started {
		return
	}
	desktop, there := d.session(said["session"])
	if !there {
		d.state.Trouble = ""
		d.show()
		d.state.Trouble = "session"
		d.show()
		return
	}
	typed.Move(d.answer, answer)
	ctx, giveUp := context.WithTimeout(context.Background(), d.patience)
	d.giveUp = giveUp
	d.state.Checking, d.state.Trouble = true, ""
	d.show()
	d.checks.Go(func() { d.check(ctx, name, d.answer[:len(answer)], desktop, last{person, desktop.id}) })
}

// check sees one login to its end, and tells the window how it goes.
func (d *desk) check(ctx context.Context, name string, answer []byte, desktop session, chosen last) {
	ended := make(chan error, 1)
	go func() { ended <- d.greetd.login(ctx, name, answer, desktop) }()
	select {
	case err := <-ended:
		d.settle(err, chosen)
	case <-ctx.Done():
		d.turn.Lock()
		d.state.Checking, d.state.Waiting = false, true
		if errors.Is(ctx.Err(), context.DeadlineExceeded) {
			d.state.Trouble = "slow"
		}
		d.show()
		d.turn.Unlock()
		d.settle(<-ended, chosen)
	}
}

// settle says what came of a check that has ended. What greetd says to one that was given up is no news.
func (d *desk) settle(err error, chosen last) {
	d.turn.Lock()
	defer d.turn.Unlock()
	d.giveUp()
	d.giveUp = nil
	switch {
	case err == nil:
		d.state.Started, d.state.Trouble = true, ""
		d.keep(chosen)
	case d.state.Waiting:
	case errors.Is(err, errRefused):
		d.state.Trouble = "refused"
	case errors.Is(err, errNoSession):
		d.state.Trouble = "session"
	default:
		// The reasons that come here have nothing to do with who was chosen.
		fmt.Fprintln(os.Stderr, err)
		d.state.Trouble = "greetd"
	}
	d.state.Checking, d.state.Waiting = false, false
	d.show()
}

// end gives up what is under way, as there is no window any longer, and waits until greetd has nothing more of it.
func (d *desk) end() {
	d.turn.Lock()
	d.gone = true
	if d.giveUp != nil {
		d.giveUp()
	}
	d.turn.Unlock()
	d.checks.Wait()
}

// asked returns the login name that a line is about, and the number of the account if it was chosen from the
// people. The name is empty for a line about nobody.
func (d *desk) asked(said map[string]any) (string, uint32) {
	if name, ok := said["login"].([]byte); ok {
		return string(name), 0
	}
	if at, ok := said["person"].(int); ok && at >= 1 && at <= len(d.people) {
		return d.people[at-1].name, d.people[at-1].uid
	}
	return "", 0
}

func (d *desk) session(id any) (session, bool) {
	wanted, _ := id.([]byte)
	for _, one := range d.sessions {
		if one.id == string(wanted) {
			return one, true
		}
	}
	return session{}, false
}
