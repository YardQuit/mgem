#!/usr/bin/python3 -I
# SPDX-License-Identifier: GPL-3.0-or-later
"""A pinentry for the tests, which asks nobody. It answers each question with the next line of the file "words" in the
folder it lies in, and the last line again when there are no more. The line "cancel" stands for the button of that name,
"wait" for a person who does not answer, and "terminal" for a pinentry that has no window and finds no terminal. What
it was asked goes to the file "asked" there. A file "meanwhile" there is run by bash, once, before a password is
given, for what happens while somebody types it."""
import os
import subprocess
import sys
import time
import urllib.parse

HERE = os.path.dirname(os.path.abspath(__file__))
CANCELLED = "ERR 83886179 Operation cancelled <Pinentry>"


def word(keep=False):
    """Returns the next word, and leaves the others in the file, or all of them."""
    path = os.path.join(HERE, "words")
    with open(path, encoding="utf-8") as file:
        words = file.read().splitlines()
    if len(words) > 1 and not keep:
        with open(path, "w", encoding="utf-8") as file:
            file.write("\n".join(words[1:]) + "\n")
    return words[0] if words else "cancel"


def note(text):
    """Writes down what was asked, on one line."""
    with open(os.path.join(HERE, "asked"), "a", encoding="utf-8") as file:
        file.write(" ".join(text.split()) + "\n")


def say(text):
    """Answers gpg-agent."""
    print(text, flush=True)


def main():
    """Answers until it is told goodbye."""
    repeated, told = False, {}
    say("OK Pleased to meet you")
    for line in sys.stdin:
        command, _, rest = line.rstrip("\n").partition(" ")
        if command in ("SETDESC", "SETERROR"):
            told[command] = urllib.parse.unquote(rest)
        elif command == "SETREPEAT":
            repeated = True
        if command in ("GETPIN", "CONFIRM"):
            note(" ".join([command, *(told.pop(name, "") for name in ("SETERROR", "SETDESC"))]))
            meanwhile = os.path.join(HERE, "meanwhile")
            if command == "GETPIN" and os.path.exists(meanwhile):
                os.rename(meanwhile, meanwhile + ".done")
                subprocess.run(["bash", meanwhile + ".done"], check=True, stdout=sys.stderr)
            answer = word() if command == "GETPIN" else "yes"
            if answer == "wait":
                time.sleep(600)
            if answer == "terminal":
                say("ERR 83918950 Inappropriate ioctl for device <Pinentry>")
                continue
            if answer == "cancel":
                say(CANCELLED)
                continue
            if command == "GETPIN":
                if repeated:
                    say("S PIN_REPEATED")
                say("D " + urllib.parse.quote(answer))
            repeated = False
        elif command == "GETINFO":
            kind = "made-up:curses" if word(keep=True) == "terminal" else "made-up"
            say(f"D {os.getpid() if rest == 'pid' else kind}")
        say("OK")
        if command == "BYE":
            return


if __name__ == "__main__":
    main()
