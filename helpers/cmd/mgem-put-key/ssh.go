// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"context"
	"errors"
	"fmt"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"slices"
	"strings"
	"sync/atomic"
	"syscall"
	"time"
)

// A test puts others in their place.
var (
	sshProgram    = "/usr/bin/ssh"
	copyProgram   = "/usr/bin/ssh-copy-id"
	keygenProgram = "/usr/bin/ssh-keygen"
	// patience is how long a step may take, without the time in which the person is asked for a password.
	patience = 45 * time.Second
	// A program that is told to end can clean up for so long.
	grace = time.Second
)

// mostSaid is how much a program may write before it is stopped, as another computer can make it write.
const mostSaid = 1 << 20

// careful is on every run of ssh that goes to the other computer, whatever the settings say. StrictHostKeyChecking=yes
// is also how the askpass program knows the ssh that may have a password: one that ssh starts itself, for a computer on
// the way, does not have it.
var careful = []string{
	"-o", "BatchMode=no", "-o", "NumberOfPasswordPrompts=1", "-o", "ConnectTimeout=15", "-o", "SessionType=default",
	"-o", "ForkAfterAuthentication=no", "-o", "ControlMaster=no", "-o", "ControlPath=none",
	"-o", "ForwardAgent=no", "-o", "ForwardX11=no", "-o", "ClearAllForwardings=yes", "-o", "PermitLocalCommand=no",
	"-o", "RemoteCommand=none", "-o", "RequestTTY=no", "-o", "UpdateHostKeys=no", "-o", "VerifyHostKeyDNS=no",
	"-o", "NoHostAuthenticationForLocalhost=no", "-o", "CheckHostIP=no",
}

const strict = "StrictHostKeyChecking=yes"

// place is where the settings of SSH lead for what was chosen or typed.
type place struct {
	account, address, port string
	// alias is the name by which its fingerprint is kept, where the settings give one.
	alias string
	// known is the file that ssh writes the fingerprints of computers to, or empty when the settings do not say
	// plainly which it is. files are all that can be meant where ssh looks for them, also those of the whole computer,
	// and asks is whether it asks a program for them too.
	known string
	files []string
	asks  bool
	// algorithms are the ways of signing by a key that ssh would use, without those by a certificate.
	algorithms string
}

// asker is what ssh calls the account and the computer when it asks for the password.
func (p *place) asker() string {
	if p.alias != "" {
		return p.account + "@" + p.alias
	}
	return p.account + "@" + p.address
}

// keptAs is the name by which the fingerprint is kept.
func (p *place) keptAs() string {
	switch {
	case p.alias != "":
		return p.alias
	case p.port != "22":
		return "[" + strings.ToLower(p.address) + "]:" + p.port
	}
	return strings.ToLower(p.address)
}

// ending is how a program ended: its code, the last word of the askpass program, and whether it was stopped for being
// slow or saying too much.
type ending struct {
	code  int
	asked string
	slow  bool
}

// handed are the settings of the session that the programs which are started get: who the person is, where ssh-agent,
// the folders and the tickets of Kerberos are, and what the window for passwords needs to be shown and to look right.
// No others go on, as a shell takes functions and ssh-copy-id takes ports and what it is to leave out from there.
var handed = []string{"HOME", "USER", "LOGNAME", "XDG_RUNTIME_DIR", "SSH_AUTH_SOCK", "GNUPGHOME", "PINENTRY_BINARY",
	"DISPLAY", "WAYLAND_DISPLAY", "XAUTHORITY", "DBUS_SESSION_BUS_ADDRESS", "XDG_SESSION_TYPE", "XDG_CURRENT_DESKTOP",
	"KDE_FULL_SESSION", "XDG_CONFIG_HOME", "XDG_DATA_HOME", "XDG_STATE_HOME", "XDG_CACHE_HOME", "XDG_DATA_DIRS",
	"KRB5CCNAME", "QT_QPA_PLATFORM", "QT_QPA_PLATFORMTHEME"}

// environment is what the programs that are started get. A ProxyCommand can be in a folder of the person's own, and
// nothing there comes before the system's ssh.
func environment(more ...string) []string {
	folders := []string{"/usr/bin", "/usr/local/bin"}
	for _, one := range filepath.SplitList(os.Getenv("PATH")) {
		// One that is no whole path stands for wherever a program is.
		if filepath.IsAbs(one) && !slices.Contains(folders, one) {
			folders = append(folders, one)
		}
	}
	all := []string{"PATH=" + strings.Join(folders, ":")}
	for _, name := range handed {
		if value, set := os.LookupEnv(name); set {
			all = append(all, name+"="+value)
		}
	}
	return append(all, more...)
}

// limited hands on what a program writes as far as there is room. Then it fails, and so does the program.
type limited struct {
	to   io.Writer
	room int
	full atomic.Bool
}

func (l *limited) Write(data []byte) (int, error) {
	if len(data) > l.room {
		l.full.Store(true)
		return 0, errors.New("it writes too much")
	}
	l.room -= len(data)
	return l.to.Write(data)
}

// run runs a program until it ends, as start does.
func (e *errand) run(stopping context.Context, out io.Writer, more []string, program string, words ...string) ending {
	return e.start(stopping, nil, out, nil, more, program, words...)()
}

// start starts a program in a group of its own, and returns what waits until it has ended and leaves none of the group
// behind. What it complains of goes to the file "said" in the folder, and so does what it prints where "out" is nil. It
// is stopped as soon as the askpass program has refused an answer, and when it takes too long, unless "free" says that
// it may take the time it needs.
func (e *errand) start(stopping context.Context, in *os.File, out io.Writer, free func() bool, more []string,
	program string, words ...string) func() ending {
	failed := func() ending { return ending{code: -1} }
	asked, said := filepath.Join(e.folder, "asked"), filepath.Join(e.folder, "said")
	os.WriteFile(asked, nil, 0o600)
	complaints, err := os.Create(said)
	if err != nil {
		return failed
	}
	command := exec.Command(program, words...)
	complained := &limited{to: complaints, room: mostSaid}
	printed := complained
	if out != nil {
		printed = &limited{to: out, room: mostSaid}
	}
	command.Stdout, command.Stderr = printed, complained
	if in != nil {
		command.Stdin = in
	}
	flooded := func() bool { return printed.full.Load() || complained.full.Load() }
	// The language of what is said is the one that is read here, and what is asked can have any letters.
	command.Env = append(environment("LC_ALL=C.UTF-8", "SSH_ASKPASS="+e.askpass, "SSH_ASKPASS_REQUIRE=force",
		"MGEM_ASKED="+asked, fmt.Sprint("MGEM_PUTTER=", os.Getpid())), more...)
	// When this program is killed outright, the one started here is told to end, and askssh.py ends with it too. An ssh
	// below ssh-copy-id that asks for nothing goes on with what the person agreed to, and ends by itself.
	command.SysProcAttr = &syscall.SysProcAttr{Setpgid: true, Pdeathsig: syscall.SIGTERM}
	command.WaitDelay = grace
	if err := command.Start(); err != nil {
		complaints.Close()
		return failed
	}
	return func() ending {
		defer complaints.Close()
		return e.attend(stopping, command, asked, flooded, free)
	}
}

// attend waits for what start has started. "asked" is the file in which the askpass program tells how it goes.
func (e *errand) attend(stopping context.Context, command *exec.Cmd, asked string, flooded, free func() bool) ending {
	group := -command.Process.Pid
	defer syscall.Kill(group, syscall.SIGKILL)
	ended := make(chan struct{})
	go func() {
		command.Wait()
		close(ended)
	}()
	stop := func() {
		syscall.Kill(group, syscall.SIGTERM)
		select {
		case <-ended:
		case <-time.After(grace):
			syscall.Kill(group, syscall.SIGKILL)
			<-ended
		}
	}
	const tick = 100 * time.Millisecond
	ticks := time.NewTicker(tick)
	defer ticks.Stop()
	for spent := time.Duration(0); ; {
		select {
		case <-ended:
			return ending{code: command.ProcessState.ExitCode(), asked: lastLine(asked), slow: flooded()}
		case <-stopping.Done():
			stop()
			return ending{code: -1}
		case <-ticks.C:
		}
		last := lastLine(asked)
		if last != "asking" && (free == nil || !free()) {
			spent += tick
		}
		if last != "" && last != "asking" && last != "given" {
			stop()
			return ending{code: -1, asked: last}
		}
		// ssh writes its log itself, so that is looked at from time to time.
		if spent > patience || flooded() || size(e.logPath()) > mostSaid {
			stop()
			return ending{code: -1, asked: last, slow: true}
		}
	}
}

func (e *errand) logPath() string { return filepath.Join(e.folder, "log") }

func size(path string) int64 {
	about, err := os.Stat(path)
	if err != nil {
		return 0
	}
	return about.Size()
}

func lastLine(path string) string {
	text, _ := os.ReadFile(path)
	all := strings.Split(strings.TrimSpace(string(text)), "\n")
	return all[len(all)-1]
}

// target is how ssh is told where to go, with the port that was found out once it was. After "--" nothing is an option.
func (e *errand) target() []string {
	var words []string
	if e.Account != "" {
		words = append(words, "-l", e.Account)
	}
	port := e.Port
	if e.to != nil {
		port = e.to.port
	}
	if port != "" {
		words = append(words, "-p", port)
	}
	return append(words, "--", e.Host)
}

// resolve asks ssh where its settings lead. Without an answer it returns nil and what ssh said.
func (e *errand) resolve(stopping context.Context) (*place, string) {
	var out strings.Builder
	ended := e.run(stopping, &out, nil, sshProgram, append([]string{"-G"}, e.target()...)...)
	if ended.code != 0 {
		return nil, e.said()
	}
	to := &place{}
	for line := range strings.Lines(out.String()) {
		word, rest, _ := strings.Cut(strings.TrimSpace(line), " ")
		switch word {
		case "user":
			to.account = rest
		case "hostname":
			to.address = rest
		case "port":
			to.port = rest
		case "hostkeyalias":
			to.alias = rest
		case "userknownhostsfile":
			to.known = firstFile(rest)
			to.files = append(to.files, filesMeant(rest)...)
		case "globalknownhostsfile":
			to.files = append(to.files, filesMeant(rest)...)
		case "knownhostscommand":
			to.asks = rest != "none"
		case "pubkeyacceptedalgorithms":
			to.algorithms = strings.Join(slices.DeleteFunc(strings.Split(rest, ","),
				func(one string) bool { return strings.Contains(one, "-cert-") }), ",")
		}
	}
	return to, ""
}

// firstFile returns the first of the files that ssh names, with blanks between them, or an empty text where that is not
// plain: a path can have blanks too, which ssh does not mark.
func firstFile(names string) string {
	parts := strings.Split(names, " ")
	for n, part := range parts {
		if !filepath.IsAbs(part) {
			return ""
		}
		// The next part can be a file in a folder whose name ends with a blank.
		if _, err := os.Lstat(strings.Join(parts[:n], " ") + " "); n > 0 && err == nil {
			return ""
		}
	}
	if parts[0] == os.DevNull {
		return ""
	}
	return parts[0]
}

// filesMeant returns every path that the names of files can stand for, as a blank can be between two or in one.
func filesMeant(names string) []string {
	var all []string
	parts := strings.Split(names, " ")
	for from := range parts {
		for to := from; to < len(parts); to++ {
			if path := strings.Join(parts[from:to+1], " "); filepath.IsAbs(path) {
				all = append(all, path)
			}
		}
	}
	return all
}

func (e *errand) said() string {
	text, _ := os.ReadFile(filepath.Join(e.folder, "said"))
	var kept []string
	for line := range strings.Lines(string(text)) {
		// What ssh-copy-id tells of its own work.
		if !strings.Contains(line, ": INFO: ") {
			kept = append(kept, line)
		}
	}
	return strings.Join(kept, "")
}

// trial tries to log in with the key and nothing else. It returns the log of that ssh, and whether it got in, which ssh
// shows by a command of its own here that only follows a login.
func (e *errand) trial(stopping context.Context, wrong bool) (string, bool, ending) {
	log, entered := e.logPath(), filepath.Join(e.folder, "entered")
	os.Remove(log)
	os.Remove(entered)
	defer os.Remove(log)
	more := []string{"MGEM_KEY=" + e.Key, "MGEM_KEY_NAME=" + e.Label, "MGEM_ENTERED=" + entered}
	if wrong {
		more = append(more, "MGEM_WRONG=1")
	}
	words := append([]string{"-v", "-E", log, "-o", strict, "-o", "PermitLocalCommand=yes",
		"-o", `LocalCommand=: > "$MGEM_ENTERED"`}, careful...)
	// ssh fills in what stands after a "%" in the name of a key. ssh-agent stays within reach, as the ssh for a
	// computer on the way needs it: with "IdentityAgent=none" here that one would have none either.
	words = append(words, "-i", strings.ReplaceAll(e.Key, "%", "%%"), "-o", "PubkeyAuthentication=yes",
		"-o", "IdentitiesOnly=yes", "-o", "AddKeysToAgent=no", "-o", "PreferredAuthentications=publickey")
	// A certificate beside the key would log in in its place.
	if e.to.algorithms != "" {
		words = append(words, "-o", "PubkeyAcceptedAlgorithms="+e.to.algorithms)
	}
	ended := e.run(stopping, nil, more, sshProgram, append(append(words, e.target()...), "exit 0")...)
	text, _ := os.ReadFile(log)
	_, err := os.Stat(entered)
	return string(text), err == nil, ended
}

// collect lets ssh write the fingerprint of the computer to a new file, with no way to log in.
func (e *errand) collect(stopping context.Context, path string) {
	words := append([]string{"-o", "StrictHostKeyChecking=accept-new", "-o", `UserKnownHostsFile="` + path + `"`,
		"-o", "GlobalKnownHostsFile=/dev/null", "-o", "KnownHostsCommand=none", "-o", "PreferredAuthentications=none",
		"-o", "PubkeyAuthentication=no", "-o", "PasswordAuthentication=no", "-o", "KbdInteractiveAuthentication=no"},
		careful...)
	e.run(stopping, nil, nil, sshProgram, append(append(words, e.target()...), "exit 0")...)
}

// install sends the public part with ssh-copy-id, which knows what other systems want, and returns what was said.
func (e *errand) install(stopping context.Context) (string, ending) {
	// ssh-copy-id gives the name of this file to a shell, so it is one of our own.
	public := filepath.Join(e.folder, "key.pub")
	if err := os.WriteFile(public, []byte(e.Line+"\n"), 0o600); err != nil {
		return err.Error(), ending{code: -1}
	}
	words := append([]string{"-f", "-i", public, "-o", strict}, careful...)
	more, login := e.byPassword()
	words = append(append(words, "-o", "LogLevel=ERROR"), login...)
	if e.Account != "" {
		words = append(words, "-o", "User="+e.Account)
	}
	// Without a port it takes one from its environment.
	words = append(words, "-p", e.to.port)
	ended := e.run(stopping, nil, more, copyProgram, append(words, "--", e.Host)...)
	return e.said(), ended
}

// byPassword returns what the askpass program is to know, and the words for ssh, to log in by the password of the
// account and nothing else.
func (e *errand) byPassword() (more, login []string) {
	return []string{"MGEM_LOGIN=" + e.to.asker(), "MGEM_ACCOUNT=" + e.to.account, "MGEM_COMPUTER=" + e.Name},
		[]string{"-o", "PubkeyAuthentication=no", "-o", "PreferredAuthentications=password,keyboard-interactive"}
}

// findings are what the log of a trial says.
type findings struct {
	// unverified is whether ssh did not take the fingerprint of the computer.
	unverified bool
	// connected is whether something answered, and reason the last that ssh had to say of its own accord.
	connected bool
	reason    string
	// knows is whether it has the key among those of the account, and loggedIn whether that key then logged in. It is
	// turnedDown when it was used and did not do, or not alone. entered is whether anything logged in.
	knows, loggedIn, turnedDown, entered bool
	heldOff                              bool
	// partly is whether a key was taken and something else is wanted after it.
	partly bool
	// methods are the ways to log in that it has, as it names them before anything was taken.
	methods []string
}

// takesPasswords is whether one can log in there by the password of the account.
func (f *findings) takesPasswords() bool {
	return slices.Contains(f.methods, "password") || slices.Contains(f.methods, "keyboard-interactive")
}

// read finds in the log of ssh what came of a trial with the key of this fingerprint. The other computer can add any
// line there, also before its fingerprint is looked at: ssh writes down the reason that it gives for hanging up, and
// what it says for debugging, with the ends of its lines. So nothing that is found here decides on trust, or on what
// gets a password.
func read(log, print string) findings {
	var found findings
	// Whether the key that was tried last is this one, and was taken so far. The settings can name others.
	ours := false
	for line := range strings.Lines(log) {
		line = strings.TrimRight(line, "\r\n")
		found.entered = found.entered || strings.HasPrefix(line, "Authenticated to ")
		switch {
		case line == "Host key verification failed.":
			found.unverified = true
		case line == "debug1: Connection established.":
			found.connected = true
		case strings.HasPrefix(line, "debug1: Server accepts key: "):
			// A certificate has the fingerprint of the key that it is for.
			ours = strings.Contains(line+" ", " "+print+" ") && !strings.Contains(line, "-CERT "+print)
			found.knows = found.knows || ours
		case strings.HasPrefix(line, "debug1: Offering public key: "),
			strings.HasPrefix(line, "debug1: Trying private key: "):
			ours = false
		case strings.HasPrefix(line, "Authenticated to ") && strings.HasSuffix(line, ` using "publickey".`):
			found.loggedIn = ours
		case strings.HasPrefix(line, "debug1: Authentications that can continue: "):
			found.turnedDown = found.turnedDown || ours
			if _, list, _ := strings.Cut(line, ": Authentications that can continue: "); !found.partly {
				found.methods = strings.Split(list, ",")
			}
		case line == `Authenticated using "publickey" with partial success.`:
			found.partly = true
		case strings.HasPrefix(line, "debug1: kex_exchange_identification: banner line ") &&
			(strings.HasSuffix(line, ": Not allowed at this time") || strings.HasSuffix(line, ": Exceeded MaxStartups")):
			found.heldOff = true
		}
		if line != "" && !found.unverified && !strings.HasPrefix(line, "debug") && !strings.HasPrefix(line, "OpenSSH_") {
			found.reason = line
		}
	}
	return found
}
