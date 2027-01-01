// SPDX-License-Identifier: GPL-3.0-or-later

// Command mgem-permissions shows and changes what the desktop portal keeps of what programs may do:
//
//	mgem-permissions follow               prints a line of JSON now and after each change, until its
//	                                      input ends: a list of the programs, each with its "id" and
//	                                      "leaves", a list of those with "kind", "value" and "choices"
//	mgem-permissions set KIND VALUE ID    VALUE is one of the choices of that kind: "yes", "no", or
//	                                      "ask" for the program to ask again. An empty ID stands for
//	                                      all programs without one
//
// The portal keeps more than this shows: what only programs care about, and which files they were given.
package main

import (
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"os"
)

const usage = "usage: mgem-permissions follow | set KIND VALUE ID"

func main() {
	if err := run(os.Args[1:], os.Stdin, os.Stdout); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}

func run(arguments []string, in io.Reader, out io.Writer) error {
	switch {
	case len(arguments) == 1 && arguments[0] == "follow":
		return follow(in, json.NewEncoder(out))
	case len(arguments) == 4 && arguments[0] == "set":
		return set(arguments[1], arguments[2], arguments[3])
	}
	return errors.New(usage)
}
