# SPDX-License-Identifier: GPL-3.0-or-later
"""Asks the person for a password by pinentry, for programs that do not do so themselves. gpg does."""
import os
import re
import urllib.parse

from keeping import LONG_PATIENCE, Refused, read, run, seen

# Seconds that its window stays, and bytes that ssh-keygen takes for a password.
PATIENCE, MOST = 300, 1000
# The codes of libgpg-error for a person who gave none, without the part that says where they come from.
CANCELLED = (62, 99, 198)
SETTING = re.compile(rb"(?m)^[ \t]*pinentry-program[ \t]+(/.*?)[ \t]*$")


def program():
    """Returns the pinentry that gpg-agent would use."""
    home = os.environ.get("GNUPGHOME") or os.path.expanduser("~/.gnupg")
    try:
        found = SETTING.search(read(os.path.join(home, "gpg-agent.conf")))
    except Refused:
        found = None
    return os.fsdecode(found[1]) if found else "/usr/bin/pinentry"


def talk(*commands):
    """Runs pinentry with these commands and returns the lines with which it answers each."""
    script = "".join(command + "\n" for command in (*commands, "BYE"))
    answers = [[]]
    for line in run([program()], script.encode(), LONG_PATIENCE)[1].split(b"\n"):
        answers[-1].append(line)
        if line.split(b" ")[0] in (b"OK", b"ERR"):
            answers.append([])
    # The first is its greeting.
    answers = answers[1:len(commands) + 1]
    if len(answers) < len(commands):
        raise Refused("prompt")
    return answers


def shown(text):
    """Returns a text as pinentry takes it. Its window reads marks such as <b>, which a name is not to bring in."""
    lines = [re.sub("[<>&]", "\ufffd", seen(line)) for line in text.split("\n")]
    return urllib.parse.quote("\n".join(lines), safe=" ")


def ask(text, wrong="", new=False):
    """Returns the password that the person gives, as bytes, and refuses when there is none. The text says what it is
    for, and "wrong" what was wrong with the last one. A "new" one is typed twice."""
    flavour, *_, answer = talk(
        "GETINFO flavor", "SETTITLE Password", "SETPROMPT Password:", "SETDESC " + shown(text),
        *(["SETERROR " + shown(wrong)] if wrong else []),
        *(["SETREPEAT Again:", "SETREPEATERROR These are not the same. Try again."] if new else []),
        f"SETTIMEOUT {PATIENCE}", "GETPIN")
    # One that finds no way to show its window falls back to a terminal, which there is none of.
    if re.search(rb"\b(curses|tty)$", flavour[0]):
        raise Refused("prompt")
    if answer[-1].startswith(b"ERR"):
        code = re.match(rb"ERR (\d+)", answer[-1])
        raise Refused("cancelled" if code and int(code[1]) & 0xffff in CANCELLED else "prompt")
    if new and b"S PIN_REPEATED" not in answer:
        # Without a second time a slip of the finger would lock the person out.
        raise Refused("prompt")
    word = urllib.parse.unquote_to_bytes(b"".join(line[2:] for line in answer if line.startswith(b"D ")))
    if new and not word:
        return ask(text, "A password is needed.", new)
    if len(word) > MOST or re.search(rb"[\0\r\n]", word):
        if new:
            return ask(text, "That password cannot be used. Choose another.", new)
        raise Refused("wrong")
    return word
