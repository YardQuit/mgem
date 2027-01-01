// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"context"
	"fmt"
	"os"
	"os/exec"
	"strconv"
	"strings"
	"time"
)

// accountTime is how long the system may take to say who the people are.
const accountTime = 5 * time.Second

// account is someone who may allow a request.
type account struct {
	uid uint32
	// name is that of the account, or empty when the system knows none, and shown how the person is called.
	name, shown string
}

// accountsOf returns the accounts with these numbers, in this order. The system's own program is
// asked, which knows every place where accounts can be; Go's library knows /etc/passwd alone.
func accountsOf(people []uint32) []account {
	arguments := []string{"passwd"}
	for _, uid := range people {
		arguments = append(arguments, strconv.FormatUint(uint64(uid), 10))
	}
	limit, stop := context.WithTimeout(context.Background(), accountTime)
	defer stop()
	// It fails when it does not know one of them, and still tells of the others.
	known, err := exec.CommandContext(limit, "/usr/bin/getent", arguments...).Output()
	if len(known) == 0 {
		fmt.Fprintln(os.Stderr, "The system does not say who may allow it:", err)
	}
	return named(people, string(known))
}

// named gives each number the first account that has it in lines of the form of /etc/passwd.
func named(people []uint32, known string) []account {
	found := make([]account, len(people))
	for at, uid := range people {
		number := strconv.FormatUint(uint64(uid), 10)
		found[at] = account{uid: uid, shown: number}
		for line := range strings.Lines(known) {
			parts := strings.Split(line, ":")
			if len(parts) < 5 || parts[2] != number {
				continue
			}
			full, _, _ := strings.Cut(parts[4], ",")
			if full == "" {
				full = parts[0]
			}
			// Everybody can give themselves a full name without a question.
			found[at].name, found[at].shown = parts[0], unpiled(full)
			break
		}
	}
	return found
}
