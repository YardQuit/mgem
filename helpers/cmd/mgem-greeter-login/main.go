// SPDX-License-Identifier: GPL-3.0-or-later

// Command mgem-greeter-login logs a person in for the window of the login screen, by greetd, which asks
// PAM and starts the session. Its argument is the folder where it keeps who was chosen last.
//
// Whenever something changes it prints a line with a JSON object:
//
//	people    who can be chosen, each with an "id" and a "name", which is the full name
//	sessions  the desktops, each with an "id" and a "name"
//	person    the id of who logged in last, or 0
//	session   the id of the desktop that was chosen last, or of the one to begin with
//	checking  whether a password is being checked
//	trouble   why the last one led to nothing: "refused", "greetd" when that does not answer, "session" when
//	          the desktop could not be started, or empty
//	started   whether the session begins as soon as the login screen has ended
//
// Each line of its input is an object with an "answer", which is the password, the "session", and either
// "person" with an id or "login" with a login name that was typed. It ends with its input.
//
// Nobody is to find out here which accounts there are. Login names are never printed, not even to the window, and
// every login that is refused is told in the same way and after the same time, whatever the reason was.
//
// What is typed is only ever in the rooms of internal/typed, from the input to greetd.
package main

import (
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"time"

	"mgem/helpers/internal/lines"
	"mgem/helpers/internal/typed"
	"mgem/helpers/internal/whole"
)

// maxLine is how long a line of the input may be. A letter takes up to six bytes in JSON.
const maxLine = 16 << 10

// maxKept is how large the file with the last choice may be.
const maxKept = 4 << 10

func main() {
	if len(os.Args) != 2 {
		fmt.Fprintln(os.Stderr, "usage: mgem-greeter-login FOLDER")
		os.Exit(2)
	}
	if err := run(os.Stdin, os.Stdout, os.Args[1]); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}

func run(in io.Reader, out io.Writer, folder string) error {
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
	people, err := system().people()
	if err != nil {
		// Everyone can still type a login name.
		fmt.Fprintln(os.Stderr, "The system does not say who can log in:", err)
	}
	d := desk{people: people, sessions: sessions(sessionFolders), kept: filepath.Join(folder, "last.json"),
		greetd: greetd{path: os.Getenv("GREETD_SOCK"), message: message, step: refusalStep},
		out:    json.NewEncoder(lines.Unblocked(out))}
	d.begin()
	typed.Listen(in, line, d.told)
	return nil
}

// refusalStep is when a refusal is told: so long after Return, or a multiple of it. PAM's own pause after a wrong
// password is anything from one to three seconds, and shorter where it has stopped looking at the password.
const refusalStep = 4 * time.Second

// desk is what the window shows, and what it can ask for.
type desk struct {
	people   []account
	sessions []session
	// kept is the file with who and what was chosen last.
	kept   string
	greetd greetd
	out    *json.Encoder
	state  state
}

type choice struct {
	ID   any    `json:"id"`
	Name string `json:"name"`
}

type state struct {
	People   []choice `json:"people"`
	Sessions []choice `json:"sessions"`
	Person   int      `json:"person"`
	Session  string   `json:"session"`
	Checking bool     `json:"checking"`
	Trouble  string   `json:"trouble"`
	Started  bool     `json:"started"`
}

// last is what is kept from one login to the next. The person is the number of the account, never its name.
type last struct {
	Person  uint32 `json:"person"`
	Session string `json:"session"`
}

// begin says who and what there is to choose.
func (d *desk) begin() {
	d.state = state{People: []choice{}, Sessions: []choice{}}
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

func (d *desk) show() { d.out.Encode(d.state) }

// told takes a line of the window. It is wiped when this returns, and the next is read only then.
func (d *desk) told(line []byte) {
	said, ok := typed.Fields(line)
	if !ok || d.state.Started {
		return
	}
	answer, given := said["answer"].([]byte)
	name, person := d.asked(said)
	desktop, there := d.session(said["session"])
	if !given || name == nil {
		return
	}
	d.state.Checking, d.state.Trouble = true, ""
	d.show()
	d.state.Checking = false
	err := errNoSession
	if there {
		err = d.greetd.login(name, answer, desktop)
	}
	switch {
	case err == nil:
		d.state.Started = true
		d.keep(last{person, desktop.id})
	case errors.Is(err, errRefused):
		d.state.Trouble = "refused"
	case errors.Is(err, errNoSession):
		d.state.Trouble = "session"
	default:
		// The reasons that come here have nothing to do with who was chosen.
		fmt.Fprintln(os.Stderr, err)
		d.state.Trouble = "greetd"
	}
	d.show()
}

// asked returns the login name that a line is about, and the number of the account if it was chosen from the
// people. It returns nil for a line about nobody.
func (d *desk) asked(said map[string]any) ([]byte, uint32) {
	if name, ok := said["login"].([]byte); ok {
		return name, 0
	}
	if at, ok := said["person"].(int); ok && at >= 1 && at <= len(d.people) {
		return []byte(d.people[at-1].name), d.people[at-1].uid
	}
	return nil, 0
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
