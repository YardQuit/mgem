# SPDX-License-Identifier: GPL-3.0-or-later
"""A terminal that is made up, for the tests of the prompt: what a program writes is put on a screen of lines."""
import fcntl
import os
import pty
import re
import select
import signal
import struct
import termios
import time

failed = 0


def check(what, found, wanted):
    """Says whether what was found is what was wanted, and counts those that are not."""
    global failed
    ok = found == wanted
    failed += not ok
    print("PASS" if ok else "FAIL", what, "" if ok else f"\n  found  {found!r}\n  wanted {wanted!r}", flush=True)


class Screen:
    """What a terminal shows of what is written to it, as far as Bash and Readline ask."""

    def __init__(self, width):
        self.width, self.lines, self.row, self.column, self.wrap = width, [[]], 0, 0, False

    def put(self, text):
        """Takes what was written."""
        for match in re.finditer(r"\x1b\][^\x07\x1b]*(\x07|\x1b\\)|\x1b\[([0-9;?]*)([@-~])|\x1b[=>]|(.)", text, re.S):
            number, code, char = match[2], match[3], match[4]
            if code:
                self.control(code, int(number) if number and number.isdigit() else 0)
            elif char == "\r":
                self.column, self.wrap = 0, False
            elif char == "\n":
                self.down(1)
                self.wrap = False
            elif char == "\b":
                self.column, self.wrap = max(0, self.column - 1), False
            elif char is not None and char >= " ":
                if self.wrap:
                    self.column, self.wrap = 0, False
                    self.down(1)
                line = self.lines[self.row]
                line.extend(" " * (self.column + 1 - len(line)))
                line[self.column] = char
                if self.column == self.width - 1:
                    self.wrap = True
                else:
                    self.column += 1

    def down(self, count):
        self.row += count
        while len(self.lines) <= self.row:
            self.lines.append([])

    def control(self, code, number):
        line = self.lines[self.row]
        self.wrap = False
        if code == "A":
            self.row = max(0, self.row - max(1, number))
        elif code == "B":
            self.down(max(1, number))
        elif code == "C":
            self.column = min(self.width - 1, self.column + max(1, number))
        elif code == "D":
            self.column = max(0, self.column - max(1, number))
        elif code == "K":
            del line[self.column:]
        elif code == "J":
            del line[self.column:]
            del self.lines[self.row + 1:]
        elif code == "P":
            del line[self.column:self.column + max(1, number)]
        elif code == "@":
            line[self.column:self.column] = " " * max(1, number)
        elif code == "H":
            self.row = self.column = 0

    def text(self):
        """The lines that have something on them, without the room at their ends."""
        found = ["".join(line).strip() for line in self.lines]
        return [line.replace("\uf126", "Y") for line in found if line]


class Terminal:
    """A program on a terminal of its own, such as a shell."""

    def __init__(self, args, env, folder, width=120, **start):
        """Starts it, and waits for its first prompt as read() does with what start has."""
        self.width = width
        self.pid, self.fd = pty.fork()
        if self.pid == 0:
            os.chdir(folder)
            os.execvpe(args[0], args, env)
        fcntl.ioctl(self.fd, termios.TIOCSWINSZ, struct.pack("HHHH", 40, width, 0, 0))
        self.screen = Screen(width)
        self.raw = ""
        self.read(**start)

    def read(self, quiet=0.3, most=10):
        """Waits for a prompt with nothing after it for a while, and no longer than most seconds."""
        out, end = b"", time.time() + most
        last = None
        while time.time() < end:
            if select.select([self.fd], [], [], 0.05)[0]:
                try:
                    got = os.read(self.fd, 65536)
                except OSError:
                    break
                if not got:
                    break
                out += got
                last = time.time()
            elif last and time.time() - last > quiet and re.search(rb"(\xe2\x9d\xaf(\x1b\[0m)?|[$#>]) (\x1b\[[0-9;]*m|\x1b\\|\x1b\]133;B\x1b\\)*$", out):
                break
        self.raw = out.decode(errors="replace")
        self.screen.put(self.raw)

    def run(self, line, **how):
        """Returns what the screen shows after the line that was typed, the next prompt with it."""
        self.screen = Screen(self.width)
        os.write(self.fd, line.encode() + b"\n")
        self.read(**how)
        # An empty line leaves nothing on the screen to skip.
        return self.screen.text()[1 if line else 0:]

    def keys(self, keys):
        """Types them, without Return."""
        os.write(self.fd, keys.encode())
        self.read(quiet=0.3, most=1)

    def close(self):
        """Ends the program."""
        os.close(self.fd)
        os.kill(self.pid, signal.SIGKILL)
        os.waitpid(self.pid, 0)
