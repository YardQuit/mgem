// SPDX-License-Identifier: GPL-3.0-or-later

// Command mgem-reset puts back the usual settings of MGEM, and one's own again. "mgem reset"
// runs it. It needs no session and nothing that draws, so it works on a text console too.
// Nothing is deleted: what was there goes into a folder of its own, from which it can come back.
package main

import (
	"bufio"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"os"
	"os/exec"
	"os/signal"
	"slices"
	"strings"
	"syscall"
	"time"
)

const usage = `Usage: mgem reset PART... [--yes]   put back the usual settings of these parts
       mgem reset --undo [--yes]    put back what the last reset or undo has moved away
       mgem reset --list [--json]   show what is not as usual, and what was moved away

`

// help returns the usage and the parts.
func help() string {
	var out strings.Builder
	out.WriteString(usage + "Parts:\n")
	for _, p := range parts {
		fmt.Fprintf(&out, "  %-10s %s\n", p.name, p.says)
	}
	out.WriteString("\nIt asks before it does anything, unless --yes is given. Your documents, networks, keys and users,\n" +
		"the firewall and backups are never touched.\n")
	return out.String()
}

// wish is what the arguments ask for.
type wish struct {
	parts            []part
	undo, list, json bool
	yes, help        bool
}

// understand reads the arguments.
func understand(arguments []string) (wish, error) {
	var w wish
	for _, argument := range arguments {
		switch argument {
		case "--undo":
			w.undo = true
		case "--list":
			w.list = true
		case "--json":
			w.json = true
		case "--yes":
			w.yes = true
		case "--help", "-h":
			w.help = true
		default:
			p, known := partCalled(argument)
			if !known {
				return w, fmt.Errorf("there is no part %q", argument)
			}
			w.parts = append(w.parts, p)
		}
	}
	wishes := 0
	for _, one := range []bool{len(w.parts) > 0, w.undo, w.list} {
		if one {
			wishes++
		}
	}
	switch {
	case w.help:
	case wishes == 0:
		return w, errors.New("name the parts that are to have their usual settings, or \"all\"")
	case wishes > 1 || w.json && !w.list || w.yes && w.list:
		return w, errors.New("these do not go together")
	}
	return w, nil
}

// names returns those of the parts. "all" has every other.
func names(chosen []part) []string {
	var found []string
	for _, p := range chosen {
		if p.name == everything {
			return []string{everything}
		}
		found = append(found, p.name)
	}
	slices.Sort(found)
	return slices.Compact(found)
}

// tell prints what is about to change.
func (h homes) tell(out io.Writer, changes []change) {
	places := h.places()
	for _, c := range changes {
		fmt.Fprintf(out, "  %s\n      %s\n", h.shown(places[c.name].path), c.says)
	}
}

// agreed asks whether to go on. Only a clear yes counts, so nothing happens without anyone to ask.
func agreed(in io.Reader, out io.Writer) bool {
	fmt.Fprint(out, "Go on? [y/N] ")
	line, _ := bufio.NewReader(in).ReadString('\n')
	answer := strings.ToLower(strings.TrimSpace(line))
	return answer == "y" || answer == "yes"
}

var errRefused = errors.New("nothing was changed")

// reset puts back the usual settings of the parts.
func (h homes) reset(w wish, in io.Reader, out io.Writer) error {
	changes, err := h.changesFor(w.parts)
	if err != nil {
		return err
	}
	cut, some := h.cutOff()
	if len(changes) == 0 && !some {
		fmt.Fprintln(out, asUsual)
		return nil
	}
	if !w.yes {
		fmt.Fprintln(out, "The usual settings come back, and these files change:")
		h.tell(out, changes)
		if some {
			fmt.Fprintf(out, "Before that the %s of %s, which was cut off, is taken back.\n", cut.Doing, cut.moment())
		}
		fmt.Fprintf(out, "They are kept as they are now in a folder in %s.\n", h.shown(h.aside()))
		if !agreed(in, out) {
			return errRefused
		}
	}
	// It takes a moment and is done to the end.
	signal.Ignore(syscall.SIGINT, syscall.SIGTERM)
	unlock, err := h.lock()
	if err != nil {
		return err
	}
	defer unlock()
	if _, err := h.mend(); err != nil {
		return err
	}
	// Someone may have thought about it for long, or changed a setting meanwhile.
	if changes, err = h.changesFor(w.parts); err != nil {
		return err
	}
	if len(changes) == 0 {
		fmt.Fprintln(out, asUsual)
		return nil
	}
	name, err := h.put("reset", names(w.parts), changes, time.Now())
	if err != nil {
		return err
	}
	moved := slices.ContainsFunc(changes, func(c change) bool { return c.name == configFolder })
	if moved {
		// Without a folder there no setting could be saved in this session.
		os.MkdirAll(h.config, 0o755)
	}
	fmt.Fprintf(out, "The usual settings are back. What was there is in %s/%s,\nand \"mgem reset --undo\" puts it back.\n",
		h.shown(h.aside()), name)
	h.tellCopies(out, name)
	h.follow(out, changes)
	return nil
}

const asUsual = "These have their usual settings already."

// follow has the session that runs read one's own file for Hyprland again, as it does not notice that this has come
// or gone. All else mgem-shell sees by itself. From outside the session it says how.
func (h homes) follow(out io.Writer, changes []change) {
	if !slices.ContainsFunc(changes, func(c change) bool { return c.name == configFolder || c.name == "hyprland.lua" }) {
		return
	}
	if os.Getenv("HYPRLAND_INSTANCE_SIGNATURE") != "" {
		limit, stop := context.WithTimeout(context.Background(), 3*time.Second)
		defer stop()
		if exec.CommandContext(limit, "hyprctl", "reload").Run() == nil {
			return
		}
	}
	if h.shellRuns() {
		fmt.Fprintln(out, "The session that is running follows after \"mgem reload\" in it, or a new login.")
	}
}

// undo takes back the last reset or undo.
func (h homes) undo(w wish, in io.Reader, out io.Writer) error {
	cut, some := h.cutOff()
	var last past
	var err error
	if some {
		fmt.Fprintf(out, "The %s of %s (%s) was cut off.\n", cut.Doing, cut.moment(), strings.Join(cut.Parts, ", "))
	} else if last, err = h.last(); err != nil {
		return err
	}
	if some && !w.yes {
		if cut.Doing == "undo" {
			fmt.Fprintln(out, "It is done again from the start.")
		} else {
			fmt.Fprintln(out, "What it has moved goes back to its place.")
		}
		if !agreed(in, out) {
			return errRefused
		}
	} else if !w.yes {
		fmt.Fprintf(out, "This takes back the %s of %s (%s):\n", last.Doing, last.moment(), strings.Join(last.Parts, ", "))
		h.tell(out, last.back)
		fmt.Fprintln(out, "What is there now is kept too, and the same command brings it back.")
		if !agreed(in, out) {
			return errRefused
		}
	}
	// It takes a moment and is done to the end.
	signal.Ignore(syscall.SIGINT, syscall.SIGTERM)
	unlock, err := h.lock()
	if err != nil {
		return err
	}
	defer unlock()
	taken, err := h.mend()
	if err != nil {
		return err
	}
	if taken && cut.Doing == "reset" {
		fmt.Fprintln(out, "It is taken back.")
		h.follow(out, []change{{name: configFolder}})
		return nil
	}
	if last, err = h.last(); err != nil {
		return err
	}
	name, err := h.put("undo", last.Parts, last.back, time.Now())
	if err != nil {
		return err
	}
	fmt.Fprintf(out, "The %s of %s is taken back.\n", last.Doing, last.moment())
	h.tellCopies(out, name)
	h.follow(out, last.back)
	return nil
}

// foundCopies is said before the paths of what spare has kept.
const foundCopies = "A copy that is like nothing else, and may not be whole, was found and is kept as"

// tellCopies says where the copies in the folders of these runs are.
func (h homes) tellCopies(out io.Writer, runs ...string) {
	for _, run := range runs {
		for _, path := range h.copies(run) {
			fmt.Fprintf(out, "%s\n%s\n", foundCopies, path)
		}
	}
}

// moment returns when it was, as people write it.
func (p past) moment() string {
	at, err := time.Parse("2006-01-02_150405", p.name[:17])
	if err != nil {
		return p.name
	}
	return at.Format("2006-01-02 15:04")
}

// last returns what an undo takes back.
func (h homes) last() (past, error) {
	all := h.pasts()
	if len(all) == 0 {
		return past{}, errors.New("there is nothing to put back")
	}
	return all[0], h.behindLink(all[0].back)
}

// listing is what --json prints, for the window of the Control Panel.
type listing struct {
	Parts []listedPart `json:"parts"`
	// Undo is what an undo takes back, or null.
	Undo *listedPast `json:"undo"`
}

type listedPart struct {
	Name string `json:"name"`
	// Own says that something in it is not as usual.
	Own bool `json:"own"`
	// Problem says why it cannot have its usual settings by itself, or is empty.
	Problem string `json:"problem"`
}

type listedPast struct {
	Doing string   `json:"doing"`
	When  string   `json:"when"`
	Parts []string `json:"parts"`
	// Cut says that it did not come to its end.
	Cut bool `json:"cut"`
}

func (h homes) list(w wish, out io.Writer) error {
	var found listing
	for _, p := range parts {
		one := listedPart{Name: p.name}
		changes, err := h.changesFor([]part{p})
		if err != nil {
			one.Problem = err.Error()
		}
		// What MGEM makes is there also when all is as usual.
		one.Own = err != nil || slices.ContainsFunc(changes, func(c change) bool { return !h.places()[c.name].made })
		found.Parts = append(found.Parts, one)
	}
	cut, some := h.cutOff()
	if some {
		found.Undo = &listedPast{cut.Doing, cut.moment(), cut.Parts, true}
	} else if last, err := h.last(); err == nil {
		found.Undo = &listedPast{last.Doing, last.moment(), last.Parts, false}
	}
	if w.json {
		return json.NewEncoder(out).Encode(found)
	}
	for _, p := range found.Parts {
		state := "as usual"
		if p.Own {
			state = "changed"
		}
		fmt.Fprintf(out, "%-10s %s\n", p.Name, state)
	}
	if some {
		fmt.Fprintf(out, "\nThe %s of %s (%s) was cut off. What it has moved is in %s/%s,\nand --undo or the next reset sees to it.\n",
			cut.Doing, cut.moment(), strings.Join(cut.Parts, ", "), h.shown(h.aside()), cut.name)
	}
	if all := h.pasts(); len(all) > 0 {
		fmt.Fprintf(out, "\nMoved away, in %s, the newest first:\n", h.shown(h.aside()))
		for _, one := range all {
			fmt.Fprintf(out, "  %s  %s of %s\n", one.name, one.Doing, strings.Join(one.Parts, ", "))
		}
	}
	h.tellCopies(out, h.folders()...)
	return nil
}

// run does what the arguments ask for and returns the status to end with.
func run(arguments []string, in io.Reader, out, problems io.Writer) int {
	w, err := understand(arguments)
	if err != nil {
		fmt.Fprintf(problems, "mgem reset: %s\n\n%s", err, help())
		return 2
	}
	if w.help {
		fmt.Fprint(out, help())
		return 0
	}
	h, err := findHomes()
	if err == nil {
		switch {
		case w.list:
			err = h.list(w, out)
		case w.undo:
			err = h.undo(w, in, out)
		default:
			err = h.reset(w, in, out)
		}
	}
	if err != nil {
		fmt.Fprintf(problems, "mgem reset: %s.\n", err)
		return 1
	}
	return 0
}

func main() {
	// A terminal that closes does not stop it half way.
	signal.Ignore(syscall.SIGPIPE, syscall.SIGHUP)
	os.Exit(run(os.Args[1:], os.Stdin, os.Stdout, os.Stderr))
}
