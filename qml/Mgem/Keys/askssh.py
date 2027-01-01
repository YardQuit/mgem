#!/usr/bin/python3 -I
# SPDX-License-Identifier: GPL-3.0-or-later
"""Started by ssh when it wants something typed, while mgem-put-key has something to do on another computer. ssh closes
the pipe that askpass.sh reads, so this asks the person itself, by pinentry, and hands the password to that ssh alone.

It answers two questions, each once: that for the password of the account in MGEM_LOGIN, from an ssh that keeps to the
fingerprints that are known, and that for the password of the key in MGEM_KEY. With MGEM_ANY_KEY it answers for every
key, three times at most: the same question again means that the password did not open that key, unless the other
computer has taken a key in between, as ssh then begins again with all of them. MGEM_ACCOUNT,
MGEM_COMPUTER and MGEM_KEY_NAME are what the person knows these by, and MGEM_WRONG says that the last password was
wrong. MGEM_LOG is the log of that ssh. MGEM_PUTTER is the process of mgem-put-key: when that is killed, this ends, with
its window and the ssh that asks. To the file MGEM_ASKED go a word on how it went, and never a password: "asking", then
"given", "cancelled", "prompt" when no window can be shown, "more" when the password is wanted a second time, or "odd"
and what the other computer asked for. With MGEM_ANY_KEY a line before "asking" has the question, and before that how
many keys were taken by then."""
import contextlib
import os
import re
import select
import signal
import sys
import threading
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
sys.dont_write_bytecode = True
from keeping import Refused, seen, shortened  # noqa: E402
from pinentry import ask  # noqa: E402

# How the question for a password is put by a computer that has its own words for it, which ssh puts the account before.
PASSWORD = re.compile(r"password( for \S+)?|\S+'s password", re.IGNORECASE)
# The one program that is given a password.
SSH = "/usr/bin/ssh"
# The longest path that ssh shows in its question, in bytes.
MOST_PATH = 100
# The question of ssh itself for the password of a key.
OPENING = re.compile(r"Enter passphrase for key '(.+)': ", re.DOTALL)
# What ssh writes of a key that it is going to try, and then before it hears from the other computer.
KEY_FILE = re.compile(rb"debug1: identity file (.+) type -?\d+")
GREETING = b"debug1: Local version string "
# What its log has in place of a letter that is not plain: the number of each byte, or a second backslash.
MARKED = re.compile(rb"\\(?:([0-3][0-7]{2})|\\)")
# What ssh writes when a key was taken and more is wanted.
TAKEN = b" with partial success."
# How often the password of one key is asked for.
MOST_TIMES = 3
# How much of the path of a key is shown.
MOST_SHOWN = 80


def note(words):
    """Writes down how it goes."""
    with open(os.environ["MGEM_ASKED"], "a", encoding="utf-8") as file:
        file.write(words + "\n")


def refuse(words):
    """Notes why there is no answer. mgem-put-key ends ssh then, which would send an empty one."""
    note(words)
    time.sleep(3)
    sys.exit(1)


def strict():
    """Returns whether what asks is the ssh of the system, and was started by mgem-put-key. It can have started another
    one, for a computer on the way, which is not to get the password of this one, whatever words that has."""
    asking = os.getppid()
    with open(f"/proc/{asking}/cmdline", "rb") as file:
        words = file.read().split(b"\0")
    if not os.path.samefile(f"/proc/{asking}/exe", SSH) or b"StrictHostKeyChecking=yes" not in words:
        return False
    above = parent(asking)
    while above != int(os.environ["MGEM_PUTTER"]):
        if above <= 1 or os.path.samefile(f"/proc/{above}/exe", SSH):
            return False
        above = parent(above)
    return True


def parent(process):
    """Returns the process that has started another one."""
    with open(f"/proc/{process}/status", "rb") as file:
        return int(re.search(rb"^PPid:\s*(\d+)", file.read(), re.MULTILINE)[1])


def end_with(process, asking):
    """Waits until a process has ended, and then ends the ssh that asks, and this program."""
    with contextlib.suppress(ProcessLookupError):
        select.select([os.pidfd_open(process)], [], [])
    with contextlib.suppress(ProcessLookupError):
        os.kill(asking, signal.SIGTERM)
    os._exit(1)


def log():
    """Returns what ssh has written down so far."""
    with contextlib.suppress(OSError), open(os.environ.get("MGEM_LOG", ""), "rb") as file:
        return file.read()
    return b""


def unmarked(text):
    """Returns a text from the log of ssh with its letters as they were."""
    return MARKED.sub(lambda found: bytes([int(found[1], 8)]) if found[1] else b"\\", text)


def files_of(path):
    """Returns the keys that ssh can mean in its question, where it cuts a long path. It has them whole in its log."""
    cut = os.fsencode(path)
    if len(cut) == MOST_PATH:
        tried = filter(None, map(KEY_FILE.fullmatch, log().split(GREETING)[0].splitlines()))
        whole = {unmarked(found[1]) for found in tried}
        return [os.fsdecode(one) for one in whole if one.startswith(cut)] or [path]
    return [path]


def narrowed(path):
    """Returns a path in a length that can be shown, with the name of the file at its end."""
    return path if len(path) <= MOST_SHOWN else path[:MOST_SHOWN // 4] + "\u2026" + path[-MOST_SHOWN * 3 // 4:]


def wanted(question):
    """Returns the text for the person, or ends when this is not one of the two questions."""
    login, key = os.environ.get("MGEM_LOGIN"), os.environ.get("MGEM_KEY")
    if key and os.fsencode(question) == b"Enter passphrase for key '" + os.fsencode(key)[:MOST_PATH] + b"': ":
        return f"The password of the SSH key {os.environ['MGEM_KEY_NAME']}.\n\nThe login is tried with it."
    any_key = OPENING.fullmatch(question) if os.environ.get("MGEM_ANY_KEY") else None
    if any_key:
        meant = files_of(any_key[1])
        return (f"The password of the SSH key {narrowed(seen(meant[0] if len(meant) == 1 else any_key[1]))}.\n\n"
                f"The login to {os.environ['MGEM_COMPUTER']} is tried with it.")
    if not login:
        sys.exit(1)
    own, theirs = f"{login}'s password: ", f"({login}) "
    if question.lower() != own.lower():
        if not question.lower().startswith(theirs.lower()):
            sys.exit(1)
        said = " ".join(filter(None, map(seen, question[len(theirs):].split())))
        if not PASSWORD.fullmatch(said.removesuffix(":").strip()):
            refuse("odd " + shortened(said))
    return (f"The password of {os.environ['MGEM_ACCOUNT']} on {os.environ['MGEM_COMPUTER']}.\n\n"
            "It is used for this one login, and is not kept.")


def main():
    """Answers with the password on the pipe of ssh."""
    if len(sys.argv) != 2 or not strict():
        sys.exit(1)
    threading.Thread(target=end_with, args=(int(os.environ["MGEM_PUTTER"]), os.getppid()), daemon=True).start()
    text = wanted(sys.argv[1])
    with open(os.environ["MGEM_ASKED"], encoding="utf-8") as file:
        before = file.read().splitlines()
    wrong = os.environ.get("MGEM_WRONG")
    if os.environ.get("MGEM_ANY_KEY"):
        question, taken = ascii(sys.argv[1]), str(log().count(TAKEN))
        earlier = [line.split(" ", 1)[0] for line in before if line.endswith(" " + question)]
        # Two keys can have the same question, and then it says nothing of the first one.
        keys = len(files_of(OPENING.fullmatch(sys.argv[1])[1]))
        if len(earlier) >= MOST_TIMES * keys:
            # ssh leaves this key out then.
            sys.exit(1)
        wrong = keys == 1 and earlier[-1:] == [taken]
        note(f"{taken} {question}\nasking")
    elif before:
        refuse("more")
    else:
        note("asking")
    try:
        password = ask(text, "That was not the password. Try again." if wrong else "")
    except Refused as refused:
        refuse("prompt" if str(refused) == "prompt" else "cancelled")
    note("given")
    sys.stdout.buffer.write(password + b"\n")


if __name__ == "__main__":
    main()
