// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"context"
	"encoding/binary"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net"
	"time"

	"mgem/helpers/internal/typed"
)

const (
	// maxAnswer is how many bytes of a password PAM takes, without the end that it sets.
	maxAnswer = 511
	// maxMessage is room for a password in JSON, where one byte can take six, and what stands around it.
	maxMessage = 4 + 6*maxAnswer + 128
	// maxReply is how large a message of greetd's may be.
	maxReply = 64 << 10
	// maxRounds is how often PAM may say something before it has an outcome.
	maxRounds = 20
)

var (
	// errRefused is every reason that has to do with the person, and tells none of them.
	errRefused   = errors.New("refused")
	errNoSession = errors.New("the session could not be started")
)

// greetd is where it listens, and what is needed to speak with it.
type greetd struct {
	path string
	// message is where one with a password is made.
	message []byte
	// step is when a refusal is told.
	step time.Duration
}

// reply is what greetd says.
type reply struct {
	Type string `json:"type"`
	// Kind is that of a question or a word from PAM.
	Kind string `json:"auth_message_type"`
}

// login checks a password, which it wipes, and has greetd start the session as soon as the login screen has ended.
//
// When ctx is done the check is given up: nobody is logged in by it, but login returns only when greetd has answered,
// which can take as long as PAM does. greetd ends with a crash when nobody is there any longer to hear a no.
func (g greetd) login(ctx context.Context, name string, password []byte, wanted session) error {
	defer clear(password)
	defer clear(g.message)
	link, err := net.Dial("unix", g.path)
	if err != nil {
		return fmt.Errorf("greetd: %w", err)
	}
	defer link.Close()
	begun := time.Now()
	// One of a program that has crashed is still there and would have this one refused.
	ask(link, map[string]any{"type": "cancel_session"})
	if !g.accepted(ctx, link, name, password) {
		// It would keep the account for itself otherwise, and take nobody else's. After a wrong password
		// there is nothing to let go of, and it complains.
		link.SetDeadline(time.Now().Add(g.step))
		ask(link, map[string]any{"type": "cancel_session"})
		time.Sleep(g.step - time.Since(begun)%g.step)
		return errRefused
	}
	said, err := ask(link, map[string]any{"type": "start_session", "cmd": wanted.command, "env": wanted.environment()})
	if err != nil || said.Type != "success" {
		link.SetDeadline(time.Now().Add(g.step))
		ask(link, map[string]any{"type": "cancel_session"})
		return errNoSession
	}
	return nil
}

// accepted reports whether PAM lets someone in with this password. It gets the password for its first question,
// and one that asks for more is a no: the window has nothing for that, and the question would tell that there is
// such an account. What PAM says besides is passed over, since it speaks of a locked account only where there is one.
func (g greetd) accepted(ctx context.Context, link net.Conn, name string, password []byte) bool {
	if ctx.Err() != nil {
		return false
	}
	said, err := ask(link, map[string]any{"type": "create_session", "username": name})
	given := false
	for range maxRounds {
		switch {
		case err != nil || ctx.Err() != nil:
			return false
		case said.Type == "success":
			// Without a question nobody has shown who they are.
			return given
		case said.Type != "auth_message":
			return false
		case said.Kind == "info" || said.Kind == "error":
			said, err = ask(link, map[string]any{"type": "post_auth_message_response"})
		case said.Kind == "secret" && !given:
			given = true
			message := g.answer(password)
			clear(password)
			if message == nil {
				return false
			}
			_, err = link.Write(message)
			clear(g.message)
			if err == nil {
				said, err = hear(link)
			}
		default:
			return false
		}
	}
	return false
}

// answer makes the message with a password, in the room for it. It returns nil for one that is too long.
func (g greetd) answer(password []byte) []byte {
	if len(password) > maxAnswer {
		return nil
	}
	const before, after, figures = `{"type":"post_auth_message_response","response":"`, `"}`, "0123456789abcdef"
	at := 4
	put := func(part []byte) {
		typed.Move(g.message[at:], part)
		at += len(part)
	}
	put([]byte(before))
	for index := range password {
		switch b := password[index]; {
		case b < ' ':
			put([]byte(`\u00`))
			g.message[at], g.message[at+1] = figures[b>>4], figures[b&15]
			at += 2
		case b == '"' || b == '\\':
			g.message[at], g.message[at+1] = '\\', b
			at += 2
		default:
			g.message[at] = b
			at++
		}
	}
	put([]byte(after))
	binary.NativeEndian.PutUint32(g.message, uint32(at-4))
	return g.message[:at]
}

// ask sends a request without a password and returns the answer.
func ask(link net.Conn, request map[string]any) (reply, error) {
	data, err := json.Marshal(request)
	if err != nil {
		return reply{}, err
	}
	if _, err := link.Write(append(binary.NativeEndian.AppendUint32(nil, uint32(len(data))), data...)); err != nil {
		return reply{}, err
	}
	return hear(link)
}

func hear(link net.Conn) (reply, error) {
	var size [4]byte
	if _, err := io.ReadFull(link, size[:]); err != nil {
		return reply{}, err
	}
	length := binary.NativeEndian.Uint32(size[:])
	if length > maxReply {
		return reply{}, errors.New("greetd says too much")
	}
	data := make([]byte, length)
	if _, err := io.ReadFull(link, data); err != nil {
		return reply{}, err
	}
	var said reply
	return said, json.Unmarshal(data, &said)
}
