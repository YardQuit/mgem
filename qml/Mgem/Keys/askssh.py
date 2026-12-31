#!/usr/bin/python3 -I
# SPDX-License-Identifier: GPL-3.0-or-later
"""Started by ssh when it wants something typed, while mgem-put-key puts a key on another computer. ssh closes the pipe
that askpass.sh reads, so this asks the person itself, by pinentry, and hands the password to that ssh alone.

It answers two questions, each once: that for the password of the account in MGEM_LOGIN, from an ssh that keeps to the
fingerprints that are known, and that for the password of the key in MGEM_KEY. MGEM_ACCOUNT, MGEM_COMPUTER and
MGEM_KEY_NAME are what the person knows these by, and MGEM_WRONG says that the last password was wrong. MGEM_PUTTER is
the process of mgem-put-key: when that is killed, this ends, with its window and the ssh that asks. To the file
MGEM_ASKED go a word on how it went, and never a password: "asking", then "given", "cancelled", "prompt" when no window
can be shown, "more" when the password is wanted a second time, or "odd" and what the other computer asked for."""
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
    one, for a computer on the way, which is not to get the password of this one."""
    asking = f"/proc/{os.getppid()}"
    with open(asking + "/cmdline", "rb") as file:
        words = file.read().split(b"\0")
    return os.path.samefile(asking + "/exe", SSH) and b"StrictHostKeyChecking=yes" in words


def end_with(process, asking):
    """Waits until a process has ended, and then ends the ssh that asks, and this program."""
    with contextlib.suppress(ProcessLookupError):
        select.select([os.pidfd_open(process)], [], [])
    with contextlib.suppress(ProcessLookupError):
        os.kill(asking, signal.SIGTERM)
    os._exit(1)


def wanted(question):
    """Returns the text for the person, or ends when this is not one of the two questions."""
    login, key = os.environ.get("MGEM_LOGIN"), os.environ.get("MGEM_KEY")
    if key and os.fsencode(question) == b"Enter passphrase for key '" + os.fsencode(key)[:MOST_PATH] + b"': ":
        return f"The password of the SSH key {os.environ['MGEM_KEY_NAME']}.\n\nThe login is tried with it."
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
            "It is used to put the key there, and is not kept.")


def main():
    """Answers with the password on the pipe of ssh."""
    if len(sys.argv) != 2 or not strict():
        sys.exit(1)
    threading.Thread(target=end_with, args=(int(os.environ["MGEM_PUTTER"]), os.getppid()), daemon=True).start()
    text = wanted(sys.argv[1])
    with open(os.environ["MGEM_ASKED"], encoding="utf-8") as file:
        if file.read():
            refuse("more")
    note("asking")
    try:
        password = ask(text, "That was not the password. Try again." if os.environ.get("MGEM_WRONG") else "")
    except Refused as refused:
        refuse("prompt" if str(refused) == "prompt" else "cancelled")
    note("given")
    sys.stdout.buffer.write(password + b"\n")


if __name__ == "__main__":
    main()
