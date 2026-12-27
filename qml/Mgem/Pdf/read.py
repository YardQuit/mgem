#!/usr/bin/python3 -I
# SPDX-License-Identifier: GPL-3.0-or-later
"""Reads a PDF for a program to show:

    read.py PATH FOLDER

poppler reads the file in a sandbox (inside.py) that has no network and sees no files but the
system's own. What comes out of it is not trusted: only pictures as plain points, numbers and text
are taken, and looked at here before they are passed on.

Each line of the input is a request as JSON, and each has one answer:

    {"do": "open", "password": "..."}   {"pages": [[width, height], ...], "title": "..."}
    {"do": "draw", "page": 0, "width": 800, "height": 1100}   {"picture": 7, "file": "..."}
        in a new folder in FOLDER
    {"do": "drop", "picture": 7}   {}
    {"do": "links", "page": 0}   {"links": [{"area": [x, y, width, height], ...}]}
        with "page" and "top" where it leads to a place in the document, "uri" for an address of the
        web or for mail, and "refused" for everything else, which is not followed
    {"do": "select", "page": 0, "start": [x, y], "end": [x, y], "style": "letters"}
        {"text": "...", "areas": [...]}, by "letters", "words" or "lines"
    {"do": "find", "page": 0, "text": "..."}   {"areas": [...]}

Places are in points from the upper left corner of the page. An answer with a "problem" says what
went wrong: "password" for a missing or wrong one, "broken", "slow", "missing" for a file that
cannot be read, or "sandbox" when there is none. There is no reading without the sandbox."""
import json
import math
import os
import re
import resource
import select
import stat
import struct
import subprocess
import sys
import tempfile
import time

# Seconds for one answer, after which the sandbox is ended and begun again.
PATIENCE = 20
# Bytes for the sandbox, and for one line of an answer.
MOST_MEMORY = 4_000_000_000
MOST_TEXT = 32_000_000
# Points in a picture, 4 bytes each.
MOST_SHOWN = 40_000_000
MOST_PAGES = 100_000
# What may stand in an address, by its standard. Browsers take a backslash for a slash, and some mail
# programs attach the files that an address names.
WEB = re.compile(r"(https?://|mailto:(?!.*attach))[!-\[\]-~]{1,2000}", re.IGNORECASE)


class Refused(Exception):
    """What came out of the sandbox is not what was asked for, or did not come. Holds the problem."""


def number(value, least=-1e6, most=1e6):
    if isinstance(value, bool) or not isinstance(value, (int, float)) or not math.isfinite(value) or not least <= value <= most:
        raise Refused("broken")
    return value


def text(value):
    if not isinstance(value, str):
        raise Refused("broken")
    # Half of a pair cannot be written as UTF-8.
    return value.encode("utf-8", "replace").decode()


def areas(value):
    if not isinstance(value, list):
        raise Refused("broken")
    return [area(entry) for entry in value]


def area(value):
    if not isinstance(value, list) or len(value) != 4:
        raise Refused("broken")
    return [number(side) for side in value]


def link(entry, pages):
    """Returns what a link does, with "refused" for all that could reach out of the document."""
    if not isinstance(entry, dict):
        raise Refused("broken")
    found = {"area": area(entry.get("area"))}
    if "page" in entry:
        found.update(page=int(number(entry["page"], 0, pages - 1)), top=number(entry.get("top")))
    elif "uri" in entry and WEB.fullmatch(text(entry["uri"])):
        found["uri"] = entry["uri"]
    elif entry.get("named") in ("NextPage", "PrevPage", "FirstPage", "LastPage"):
        found["named"] = entry["named"]
    else:
        found["refused"] = True
    return found


class Sandbox:
    """inside.py with one file, in bubblewrap."""

    def __init__(self, file):
        here = os.path.dirname(os.path.abspath(__file__))
        self.file = file
        self.command = [
            "/usr/bin/bwrap", "--unshare-all", "--unshare-user", "--disable-userns", "--die-with-parent", "--new-session",
            "--cap-drop", "ALL", "--clearenv", "--setenv", "PATH", "/usr/bin", "--setenv", "LANG", "C.UTF-8",
            "--setenv", "HOME", "/tmp", "--ro-bind", "/usr", "/usr", "--symlink", "usr/lib64", "/lib64",
            "--symlink", "usr/lib", "/lib", "--symlink", "usr/bin", "/bin", "--ro-bind-try", "/etc/fonts", "/etc/fonts",
            "--ro-bind-try", "/etc/ld.so.cache", "/etc/ld.so.cache", "--dev", "/dev", "--tmpfs", "/tmp",
            "--ro-bind", os.path.join(here, "inside.py"), "/run/inside.py", "--chdir", "/",
            "/usr/bin/python3", "-I", "/run/inside.py", str(file)]
        self.process = None

    def start(self):
        def limit():
            resource.setrlimit(resource.RLIMIT_AS, (MOST_MEMORY, MOST_MEMORY))
            resource.setrlimit(resource.RLIMIT_CORE, (0, 0))

        os.lseek(self.file, 0, os.SEEK_SET)
        self.process = subprocess.Popen(self.command, stdin=subprocess.PIPE, stdout=subprocess.PIPE, bufsize=0,
                                        stderr=subprocess.DEVNULL, pass_fds=(self.file,), preexec_fn=limit)
        self.waiting = bytearray()

    def stop(self):
        if self.process:
            self.process.kill()
            self.process.communicate()
            self.process = None

    def more(self, until):
        ready, _, _ = select.select([self.process.stdout], [], [], max(0, until - time.monotonic()))
        if not ready:
            raise Refused("slow")
        data = os.read(self.process.stdout.fileno(), 1 << 20)
        if not data:
            raise Refused("broken")
        self.waiting += data

    def ask(self, request, expected=0):
        """Returns the answer and its bytes, of which there are to be as many as expected."""
        if not self.process:
            self.start()
        until = time.monotonic() + PATIENCE
        try:
            self.process.stdin.write(json.dumps(request).encode() + b"\n")
            seen = 0
            while (end := self.waiting.find(b"\n", seen)) < 0:
                seen = len(self.waiting)
                if seen > MOST_TEXT:
                    raise Refused("broken")
                self.more(until)
            answer = json.loads(self.waiting[:end])
            del self.waiting[:end + 1]
            if not isinstance(answer, dict) or answer.get("bytes") not in (0, expected):
                raise Refused("broken")
            size = answer.pop("bytes")
            while len(self.waiting) < size:
                self.more(until)
            data = bytes(self.waiting[:size])
            del self.waiting[:size]
            if self.waiting:
                raise Refused("broken")
            return answer, data
        except (OSError, ValueError, RecursionError) as error:
            raise Refused("broken") from error


class Reader:
    """Answers the requests, and begins again after one that went wrong."""

    def __init__(self, file, folder):
        self.sandbox = Sandbox(file)
        self.folder = tempfile.mkdtemp(dir=folder)
        self.password = None
        self.pages = []
        self.drawn = 0

    def ask(self, request, expected=0):
        begun = self.sandbox.process is not None
        try:
            if not begun and request["do"] != "open":
                self.sandbox.ask({"do": "open", "password": self.password})
            answer, data = self.sandbox.ask(request, expected)
        except Refused:
            self.sandbox.stop()
            raise
        if "problem" in answer:
            raise Refused("password" if answer["problem"] == "password" else "broken")
        return answer, data

    def answer(self, request):
        name = request["do"]
        if name == "drop":
            os.unlink(os.path.join(self.folder, f"{int(request['picture'])}.bmp"))
            return {}
        if name == "open":
            return self.open(request.get("password") or None)
        page = request["page"]
        if not isinstance(page, int) or not 0 <= page < len(self.pages):
            raise Refused("broken")
        return getattr(self, name)(page, request)

    def open(self, password):
        answer, _ = self.ask({"do": "open", "password": password})
        pages = answer.get("pages")
        if not isinstance(pages, list) or not 0 < len(pages) <= MOST_PAGES:
            raise Refused("broken")
        for size in pages:
            if not isinstance(size, list) or len(size) != 2:
                raise Refused("broken")
        self.pages = [[number(side, 0.01) for side in size] for size in pages]
        self.password = password
        return {"pages": self.pages, "title": text(answer.get("title"))}

    def draw(self, page, request):
        width, height = (int(number(request[side], 1, 65535)) for side in ("width", "height"))
        if width * height > MOST_SHOWN:
            raise Refused("broken")
        _, data = self.ask({"do": "draw", "page": page, "width": width, "height": height}, width * height * 4)
        if len(data) != width * height * 4:
            raise Refused("broken")
        self.drawn += 1
        path = os.path.join(self.folder, f"{self.drawn}.bmp")
        with open(path, "xb") as file:
            # A picture as plain points, from the top row down.
            file.write(struct.pack("<2sIHHI", b"BM", 54 + len(data), 0, 0, 54))
            file.write(struct.pack("<IiiHHIIiiII", 40, width, -height, 1, 32, 0, len(data), 2835, 2835, 0, 0))
            file.write(data)
        return {"picture": self.drawn, "file": path}

    def links(self, page, request):
        answer, _ = self.ask({"do": "links", "page": page})
        if not isinstance(answer.get("links"), list):
            raise Refused("broken")
        return {"links": [link(entry, len(self.pages)) for entry in answer["links"]]}

    def select(self, page, request):
        answer, _ = self.ask({"do": "select", "page": page, "start": request["start"], "end": request["end"],
                              "style": request["style"]})
        return {"text": text(answer.get("text")), "areas": areas(answer.get("areas"))}

    def find(self, page, request):
        answer, _ = self.ask({"do": "find", "page": page, "text": request["text"]})
        return {"areas": areas(answer.get("areas"))}


def main(path, folder):
    reader, problem = None, "missing"
    try:
        # Not waiting for a pipe that nobody writes to.
        file = os.open(path, os.O_RDONLY | os.O_CLOEXEC | os.O_NONBLOCK)
        if stat.S_ISREG(os.fstat(file).st_mode):
            reader = Reader(file, folder)
        if not os.access("/usr/bin/bwrap", os.X_OK):
            reader, problem = None, "sandbox"
    except OSError:
        pass
    for line in sys.stdin:
        request = json.loads(line)
        try:
            answer = reader.answer(request) if reader else {"problem": problem}
        except Refused as refused:
            answer = {"problem": str(refused)}
        print(json.dumps(answer), flush=True)
    if reader:
        reader.sandbox.stop()


if __name__ == "__main__":
    main(*sys.argv[1:])
