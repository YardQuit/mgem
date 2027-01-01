// SPDX-License-Identifier: GPL-3.0-or-later

// What this package knows of Hyprland.

package portal

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"time"

	"mgem/helpers/internal/lines"
)

// maxEvent is how long a line of Hyprland's events may be, with the title of a window in it.
const maxEvent = 1 << 17

// hyprlandEvents connects to where Hyprland says what happens.
func hyprlandEvents() (io.Reader, error) {
	session := os.Getenv("HYPRLAND_INSTANCE_SIGNATURE")
	if session == "" {
		return nil, errors.New("HYPRLAND_INSTANCE_SIGNATURE is not set")
	}
	return net.Dial("unix", filepath.Join(os.Getenv("XDG_RUNTIME_DIR"), "hypr", session, ".socket2.sock"))
}

// follow calls heard, unless it is nil, with each event and what it is about, until the events end.
func follow(events io.Reader, heard func(event, about string)) {
	said := make(chan string)
	go lines.Read(events, maxEvent, said)
	for line := range said {
		if event, about, whole := strings.Cut(line, ">>"); whole && heard != nil {
			heard(event, about)
		}
	}
}

// Patience is how long hyprctl may take. A test shortens it.
var Patience = 5 * time.Second

// AskHyprland has hyprctl answer a question in JSON, and reads that into answer.
func AskHyprland(answer any, question ...string) error {
	ctx, cancel := context.WithTimeout(context.Background(), Patience)
	defer cancel()
	command := exec.CommandContext(ctx, "hyprctl", question...)
	// Not to wait for what it has started, which keeps its output open.
	command.WaitDelay = time.Second
	out, err := command.Output()
	if err == nil {
		err = json.Unmarshal(out, answer)
	}
	if err != nil {
		return fmt.Errorf("hyprctl: %w", err)
	}
	return nil
}
