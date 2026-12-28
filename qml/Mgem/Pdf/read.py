#!/usr/bin/python3 -I
# SPDX-License-Identifier: GPL-3.0-or-later
"""Reads a PDF for a program to show:

    read.py PATH FOLDER

poppler reads the file in a sandbox (inside.py) that has no network and sees no files but the
system's own. What comes out of it is not trusted: only pictures as plain points, numbers and text
are taken, and looked at here before they are passed on.

Each line of the input is a request as JSON, and each has one answer:

    {"do": "open", "password": "..."}   {"pages": [[width, height], ...], "title": "...", "state": "..."}
        With "changes", as for "fill", they are made at once. With the "state" of an earlier answer the problem is
        "altered" when the file is not as it was then
    {"do": "draw", "page": 0, "width": 800, "height": 1100}   {"picture": 7, "file": "..."}
        in a new folder in FOLDER
    {"do": "drop", "picture": 7}   {}
    {"do": "links", "page": 0}   {"links": [{"area": [x, y, width, height], ...}]}
        with "page" and "top" where it leads to a place in the document, "uri" for an address of the
        web or for mail, and "refused" for everything else, which is not followed
    {"do": "select", "page": 0, "start": [x, y], "end": [x, y], "style": "letters"}
        {"text": "...", "areas": [...]}, by "letters", "words" or "lines"
    {"do": "find", "page": 0, "text": "..."}   {"places": [[[x, y, width, height], ...], ...]}
        with an area for each line that a place goes over. With "all" as true it is looked for in all that is seen on
        the page, also in fields and stamps, and "more" says whether the words can be there in a way that is not found
    {"do": "fields", "page": 0}   {"fields": [{"field": 65536, "area": [...], "kind": "text", ...}]}
        the fields of the form on a page, in the order of the document. All have a "name", which can be empty,
        "fixed" when they cannot be changed, and a "value". The kinds are "text", "lines" for more than one line
        and "secret" for a password, with the "most" letters or 0 and the "size" of the letters or 0; "check" and
        "radio" with a value of true or false; "choice" with its "choices", "several" when more than one can be
        chosen, "own" when another text can be written, and as value the places of those chosen or such a
        text; and "push" for a button that would start something
    {"do": "marks", "page": 0}   {"marks": [{"kind": "note", "area": [...], "text": "...", "fixed": false}, ...]}
        the notes on a page, and the "highlight", "underline" and "strikeout" of its text, which can have words too.
        One that is "fixed" is not to be changed. A very long text is cut, and "fixed" for that
    {"do": "fill", "changes": [...]}   {}
        changes the document as the file has it, one change after the other. It is always the whole list
        of them: this program keeps it, and a new sandbox gets it again. The file is not changed. A change is
        [field, value]
            for a field of the form
        {"mark": "highlight", "parts": [{"page": 0, "start": [x, y], "end": [x, y]}, ...],
         "style": "letters", "text": "..."}
            for the text that "select" finds there. The words are kept with the first part. If there is no text, they
            become a note where it starts, and without words it is a problem
        {"mark": "note", "page": 0, "at": [x, y], "text": "..."}
        {"mark": "text", "page": 0, "place": 2, "text": "..."} and {"mark": "remove", "page": 0, "place": 2}
            for other words, or to take away the mark that has this place in the list of "marks" by then, from 0
        {"mark": "redact", "places": [{"page": 0, "areas": [[x, y, width, height], ...]}, ...]}
            for places that are black when the document is saved, and nothing is seen of it before. Nothing of what was
            there is in the new file: a page that has any becomes a picture. So does one that can hide
            something that is not shown, as in a layer. Of the document no more is kept than what is seen on the
            other pages, and the links from one page to another. It is never saved over the file that was opened
        {"mark": "spare", "places": [...]}
            for some of these places that are to stay after all
    {"do": "signed"}   {"signed": true} when someone has signed the document
    {"do": "save", "pages": [[page, turn], ...], "uri": "...", "how": "new"}   {"path": "..."}
        writes a PDF with these changes and with these pages in this order, each turned to the right
        by 0, 90, 180 or 270 degrees. Without "pages" they stay as they are. "how" is "new" for a file that
        is not there yet, "unchanged" to replace one unless it is the file that was opened and has changed since,
        and "any" to replace it in any case. "path" is empty for a file in a place that has none. With the
        problem "exists" comes whether it is the "own" file that was opened, and as "target" what it leads to
        when it is a link

Places are in points from the upper left corner of the page. An answer with a "problem" says what
went wrong: "password" for a missing or wrong one, "broken", "slow", "missing" for a file that
cannot be read, or "sandbox" when there is none. There is no reading without the sandbox. For a file that
was not saved it can also be "exists", "changed", "denied", "kind", "full", "large" or "failed", and "altered" when
another program has written into the document itself, so that its pages may not be those that were seen."""
import contextlib
import ctypes
import errno
import glob
import json
import math
import mmap
import os
import re
import resource
import select
import shutil
import signal
import stat
import struct
import subprocess
import sys
import tempfile
import time
import zlib

from gi.repository import Gio, GLib

HERE = os.path.dirname(os.path.abspath(__file__))
# Python leaves out the folder of a script with -I.
sys.path.insert(0, os.path.join(HERE, "../Files"))
sys.dont_write_bytecode = True
import saving  # noqa: E402

# Seconds for one answer, after which the sandbox is ended and begun again.
PATIENCE = 20
# Seconds to write the document anew.
LONG_PATIENCE = 300
# Bytes for the sandbox, and for one line of an answer.
MOST_MEMORY = 4_000_000_000
MOST_TEXT = 8_000_000
# Points in a picture, 4 bytes each.
MOST_SHOWN = 40_000_000
# How sharp a page is that becomes a picture, in points of the picture to one of the page: 200 to an inch.
SHARP = 200 / 72
# Bytes for all pictures of pages in a new document.
MOST_PICTURES = 1_000_000_000
# How far black goes beyond an area, in points of the page. A slanted letter can reach out of its own.
BEYOND = 1
MOST_PAGES = 50_000
# Links or areas on one page.
MOST_AREAS = 20_000
MOST_FIELDS = 5_000
# Letters in a note. The window gives no room for more either.
MOST_NOTE = 100_000
# How far a selection goes: by letters, by words or by lines.
STYLES = ("letters", "words", "lines")
# Changes to a document, and choices of a field.
MOST_CHANGES = 100_000
MOST_CHOICES = 10_000
# The addresses that a link may have, in the letters that the standard allows. Browsers take a backslash
# for a slash, and some mail programs attach a file that a link names.
WEB = re.compile(r"(?=[!-\[\]-~]{1,2000}$)(https?://[^/?#].*"
                 r"|mailto:[^?]+(\?(subject|body|cc|bcc|to)=[^&]*(&(subject|body|cc|bcc|to)=[^&]*)*)?)", re.IGNORECASE)
# What the sandbox may not ask of the kernel: to look into other processes, to use its store of keys, and
# to reach anything through sockets, which do not all belong to the network.
FORBIDDEN = """ptrace process_vm_readv process_vm_writev process_madvise pidfd_getfd pidfd_open kcmp keyctl add_key
    request_key socket socketpair io_uring_setup io_uring_enter io_uring_register userfaultfd bpf perf_event_open
    unshare setns mount umount2 move_mount open_tree fsopen fsconfig fsmount fspick mount_setattr pivot_root chroot
    syslog kexec_load init_module finit_module delete_module""".split()


class Refused(Exception):
    """What came out of the sandbox is not what was asked for, or did not come. Holds the problem, and more to
    answer with it."""

    def __init__(self, problem, **more):
        super().__init__(problem)
        self.more = more


class Ending:
    """Ends the program when it is told to, but not halfway through a file of the person's. The signal cannot be
    held back instead: GIO has threads, and any of them would take it."""

    held = asked = False

    @classmethod
    def told(cls, *_):
        """Takes the signal."""
        cls.asked = True
        if not cls.held:
            sys.exit()

    @classmethod
    def hold(cls, work):
        """Does the work to its end, and ends the program after it if that was asked meanwhile."""
        cls.held = True
        try:
            return work()
        finally:
            cls.held = False
            if cls.asked:
                sys.exit()


def number(value, least=-1e6, most=1e6):
    """Returns the value if it is a number between the two."""
    # Compared first: a whole number can be too long for math. None of the comparisons holds for NaN.
    if isinstance(value, bool) or not isinstance(value, (int, float)) or not least <= value <= most:
        raise Refused("broken")
    return value


def text(value):
    """Returns the value if it is a text, with only letters that can be written."""
    if not isinstance(value, str):
        raise Refused("broken")
    # Half of a pair cannot be written as UTF-8.
    return value.encode("utf-8", "replace").decode()


def areas(value):
    """Returns the value if it is a list of areas."""
    if not isinstance(value, list) or len(value) > MOST_AREAS:
        raise Refused("broken")
    return [area(entry) for entry in value]


def area(value):
    """Returns the value if it is [x, y, width, height]."""
    if not isinstance(value, list) or len(value) != 4:
        raise Refused("broken")
    return [number(side) for side in value]


def sizes(answer):
    """Returns the sizes of the pages from the answer to "open"."""
    pages = answer.get("pages")
    if not isinstance(pages, list) or not 0 < len(pages) <= MOST_PAGES:
        raise Refused("broken")
    for size in pages:
        if not isinstance(size, list) or len(size) != 2:
            raise Refused("broken")
    return [[number(side, 0.01) for side in size] for size in pages]


def link(entry, pages):
    """Returns what a link does, with "refused" for all that could reach out of the document."""
    if not isinstance(entry, dict):
        raise Refused("broken")
    found = {"area": area(entry.get("area"))}
    uri = text(entry.get("uri", ""))
    if "page" in entry:
        found.update(page=int(number(entry["page"], 0, pages - 1)), top=number(entry.get("top")))
    elif WEB.fullmatch(uri):
        found["uri"] = uri
    elif entry.get("named") in ("NextPage", "PrevPage", "FirstPage", "LastPage"):
        found["named"] = entry["named"]
    else:
        found["refused"] = True
    return found


def filling(value, choices=MOST_CHOICES):
    """Returns the value if it can be that of a field: a text, true or false, or places in a list of choices."""
    if isinstance(value, bool):
        return value
    if isinstance(value, list) and len(value) <= choices:
        places = [int(number(place, 0, choices - 1)) for place in value]
        # A long one that came again and again would fill the memory of the window.
        if len(set(places)) != len(places):
            raise Refused("broken")
        return places
    return text(value)


def field(entry):
    """Returns what a field of a form is."""
    if not isinstance(entry, dict):
        raise Refused("broken")
    kind = entry.get("kind")
    found = {"field": int(number(entry.get("field"), 0, 2 ** 32)), "area": area(entry.get("area")), "kind": kind,
             "name": text(entry.get("name")), "fixed": entry.get("fixed") is not False}
    if kind in ("text", "lines", "secret"):
        found.update(value=text(entry.get("value")), most=int(number(entry.get("most"))))
    elif kind in ("check", "radio", "push"):
        found["value"] = entry.get("value") is True
    elif kind == "choice":
        choices = entry.get("choices")
        if not isinstance(choices, list) or len(choices) > MOST_CHOICES or isinstance(entry.get("value"), bool):
            raise Refused("broken")
        found.update(choices=[text(choice) for choice in choices], value=filling(entry.get("value"), len(choices)),
                     several=entry.get("several") is True, own=entry.get("own") is True)
    else:
        raise Refused("broken")
    if "size" in entry:
        found["size"] = number(entry["size"], 0)
    return found


def mark(entry):
    """Returns what a mark on a page is."""
    if not isinstance(entry, dict) or entry.get("kind") not in ("note", "highlight", "underline", "strikeout"):
        raise Refused("broken")
    words = text(entry.get("text"))
    return {"kind": entry["kind"], "area": area(entry.get("area")), "text": words[:MOST_NOTE],
            "fixed": entry.get("fixed") is not False or len(words) > MOST_NOTE}


def redaction(entry, pages):
    """Returns the place if it is one that can become black, in a document with so many pages."""
    if not isinstance(entry, dict) or not entry.get("areas"):
        raise Refused("broken")
    found = areas(entry["areas"])
    if any(wide <= 0 or high <= 0 for _, _, wide, high in found):
        raise Refused("broken")
    return {"page": int(number(entry.get("page"), 0, pages - 1)), "areas": found}


def for_poppler(changes):
    """Returns the changes without those that say what becomes black, which are not made in the sandbox."""
    return [one for one in changes if isinstance(one, list) or one["mark"] not in ("redact", "spare")]


def blackening(changes):
    """Returns the areas that become black after these changes, by page."""
    places = {}
    for one in changes:
        if isinstance(one, dict) and one["mark"] in ("redact", "spare"):
            for place in one["places"]:
                key = json.dumps(place, sort_keys=True)
                if one["mark"] == "redact":
                    places[key] = place
                else:
                    places.pop(key, None)
    found = {}
    for place in places.values():
        found.setdefault(place["page"], []).extend(place["areas"])
    return found


def blackened(data, size, shown, black):
    """Returns the points of a page, of 4 bytes each, as ones of 3 bytes with these areas of the page in black."""
    width, height = size
    points = bytearray(width * height * 3)
    for to, by in enumerate((2, 1, 0)):
        points[to::3] = data[by::4]
    across, down = width / shown[0], height / shown[1]
    rows = {}
    for left, top, wide, high in black:
        part = tuple(max(0, min(width, side)) for side in (math.floor((left - BEYOND) * across),
                                                           math.ceil((left + wide + BEYOND) * across)))
        for row in range(max(0, math.floor((top - BEYOND) * down)),
                         min(height, math.ceil((top + high + BEYOND) * down))):
            rows.setdefault(row, set()).add(part)
    for row, parts in rows.items():
        done = 0
        # Each point once, however many areas there are.
        for start, end in sorted(parts):
            start = max(start, done)
            if end > start:
                points[(row * width + start) * 3:(row * width + end) * 3] = bytes((end - start) * 3)
                done = end
    return points


def spot(value):
    """Returns the value if it is a place [x, y]."""
    if not isinstance(value, list) or len(value) != 2:
        raise Refused("broken")
    return [number(side) for side in value]


def change(entry, pages):
    """Returns a change if it is one that can be made in a document with so many pages."""
    def page(where):
        return int(number(where.get("page"), 0, pages - 1))

    if isinstance(entry, list) and len(entry) == 2:
        return [int(number(entry[0], 0, 2 ** 32)), filling(entry[1])]
    if not isinstance(entry, dict):
        raise Refused("broken")
    kind = entry.get("mark")
    if kind == "highlight":
        parts = entry.get("parts")
        if not isinstance(parts, list) or not 0 < len(parts) <= pages or entry.get("style") not in STYLES:
            raise Refused("broken")
        return {"mark": kind, "style": entry["style"], "text": text(entry.get("text")),
                "parts": [{"page": page(part), "start": spot(part.get("start")), "end": spot(part.get("end"))}
                          for part in parts]}
    if kind == "note":
        return {"mark": kind, "page": page(entry), "at": spot(entry.get("at")), "text": text(entry.get("text"))}
    if kind in ("redact", "spare"):
        places = entry.get("places")
        if not isinstance(places, list) or not 0 < len(places) <= MOST_CHANGES:
            raise Refused("broken")
        return {"mark": kind, "places": [redaction(place, pages) for place in places]}
    if kind not in ("text", "remove"):
        raise Refused("broken")
    found = {"mark": kind, "page": page(entry), "place": int(number(entry.get("place"), 0, MOST_AREAS))}
    return {**found, "text": text(entry.get("text"))} if kind == "text" else found


def touched(changes):
    """Returns the fields that changes put something in, and the pages whose marks they change."""
    fields = {one[0] for one in changes if isinstance(one, list)}
    marks = [one for one in changes if isinstance(one, dict)]
    return sorted(fields), sorted({part["page"] for one in marks for part in one.get("parts", [one])})


def words(changes):
    """Returns the words that are to be in the marks of the document after these changes. Those on a page where a mark
    was changed or taken away later are left out, as they may be the ones."""
    found, unsure = [], set()
    for one in reversed([one for one in changes if isinstance(one, dict)]):
        pages = {part["page"] for part in one.get("parts", [one])}
        # poppler leaves out a mark of the order of bytes at the beginning.
        if one.get("text") and not pages & unsure:
            found.append(one["text"].removeprefix("\ufeff")[:MOST_NOTE])
        if one["mark"] in ("text", "remove"):
            unsure |= pages
    return found


def alike(some, others):
    """Returns whether two lists of marks are the same, but for how exactly a file has their places."""
    return len(some) == len(others) and all(
        {**one, "area": 0} == {**other, "area": 0} and all(abs(a - b) < 0.1 for a, b in zip(one["area"], other["area"]))
        for one, other in zip(some, others))


def seccomp():
    """Returns an open file with the filter for bubblewrap that refuses what is FORBIDDEN."""
    library = ctypes.CDLL("libseccomp.so.2", use_errno=True)
    library.seccomp_init.restype = ctypes.c_void_p
    library.seccomp_init.argtypes = [ctypes.c_uint32]
    library.seccomp_rule_add_array.argtypes = [ctypes.c_void_p, ctypes.c_uint32, ctypes.c_int, ctypes.c_uint,
                                               ctypes.c_void_p]
    library.seccomp_export_bpf.argtypes = [ctypes.c_void_p, ctypes.c_int]
    allow, refuse = 0x7fff0000, 0x00050000 | errno.EPERM
    rules = library.seccomp_init(allow)
    if not rules:
        raise OSError("no filter")
    for name in FORBIDDEN:
        call = library.seccomp_syscall_resolve_name(name.encode())
        # This computer's kind may not have it.
        if call != -1 and library.seccomp_rule_add_array(rules, refuse, call, 0, None) != 0:
            raise OSError(f"no filter for {name}")
    file = os.memfd_create("filter")
    if library.seccomp_export_bpf(rules, file) != 0:
        raise OSError("no filter")
    return file


def wait(files, until, writing=False):
    """Waits until one of the files can be read, or written to."""
    ready = select.select([] if writing else files, files if writing else [], [], max(0, until - time.monotonic()))
    if not any(ready):
        raise Refused("slow")


class Sandbox:
    """A script of ours with one file, in bubblewrap: inside.py, or another one. It gets the words after the path of
    the file, and has room for so many bytes of files of its own, which are in memory. It can read a folder of
    pictures."""

    def __init__(self, file, script="inside.py", *words, room=100_000_000, pictures=None):
        self.file = file
        self.filter = seccomp()
        self.command = [
            "/usr/bin/bwrap", "--unshare-all", "--unshare-user", "--disable-userns", "--die-with-parent",
            "--new-session", "--cap-drop", "ALL", "--clearenv", "--setenv", "PATH", "/usr/bin",
            "--setenv", "LANG", "C.UTF-8", "--setenv", "HOME", "/tmp", "--ro-bind", "/usr", "/usr",
            "--symlink", "usr/lib64", "/lib64", "--symlink", "usr/lib", "/lib", "--symlink", "usr/bin", "/bin",
            "--ro-bind-try", "/etc/fonts", "/etc/fonts", "--ro-bind-try", "/etc/ld.so.cache", "/etc/ld.so.cache",
            "--dev", "/dev", "--size", str(room), "--tmpfs", "/tmp",
            "--ro-bind", os.path.join(HERE, script), "/run/" + script,
            *(("--ro-bind", pictures, "/run/pictures") if pictures else ()),
            "--seccomp", str(self.filter), "--remount-ro", "/dev", "--remount-ro", "/", "--chdir", "/",
            "/usr/bin/python3", "-I", "/run/" + script, "/run/file.pdf", *words]
        self.process = None

    def way(self):
        """Returns the option that brings the file in. It is bound, since an open file can have its times and rights
        changed. One that another program has put a new one in the place of has no name to bind it by, and is
        copied."""
        try:
            named = os.path.samestat(os.stat(os.readlink(f"/proc/self/fd/{self.file}")), os.fstat(self.file))
        except OSError:
            named = False
        os.lseek(self.file, 0, os.SEEK_SET)
        return "--ro-bind-fd" if named else "--ro-bind-data"

    def start(self):
        """Begins a new sandbox."""
        def limit():
            resource.setrlimit(resource.RLIMIT_AS, (MOST_MEMORY, MOST_MEMORY))

        os.lseek(self.filter, 0, os.SEEK_SET)
        at = self.command.index("--seccomp")
        command = [*self.command[:at], self.way(), str(self.file), "/run/file.pdf", *self.command[at:]]
        self.process = subprocess.Popen(command, stdin=subprocess.PIPE, stdout=subprocess.PIPE, bufsize=0,
                                        stderr=subprocess.DEVNULL, pass_fds=(self.file, self.filter), preexec_fn=limit)
        os.set_blocking(self.process.stdin.fileno(), False)
        self.waiting = bytearray()

    def stop(self):
        """Ends it, without waiting for anything that it could keep open."""
        if self.process:
            self.process.kill()
            self.process.stdin.close()
            self.process.stdout.close()
            self.process.wait()
            self.process = None

    def end(self):
        """Ends it for good."""
        self.stop()
        os.close(self.filter)

    def write(self, data, until):
        """Hands over a request. One that is not taken in time is refused."""
        while data:
            wait([self.process.stdin], until, writing=True)
            data = data[os.write(self.process.stdin.fileno(), data):]

    def pour(self, request, most):
        """Hands over the only request there is, and yields what comes out until the script ends, at most so many
        bytes. It is whole only if this comes to its end."""
        self.start()
        until = time.monotonic() + LONG_PATIENCE
        try:
            self.write(json.dumps(request).encode() + b"\n", until)
            while True:
                wait([self.process.stdout], until)
                data = os.read(self.process.stdout.fileno(), 1 << 20)
                if not data:
                    break
                most -= len(data)
                if most < 0:
                    raise Refused("broken")
                yield data
            if self.process.wait(max(0.1, until - time.monotonic())) != 0:
                raise Refused("broken")
        except BrokenPipeError as error:
            raise Refused("broken") from error
        except subprocess.TimeoutExpired as error:
            raise Refused("slow") from error
        finally:
            self.end()

    def more(self, until):
        """Waits for more of an answer."""
        wait([self.process.stdout], until)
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
            self.write(json.dumps(request).encode() + b"\n", until)
            seen = 0
            while (end := self.waiting.find(b"\n", seen)) < 0:
                seen = len(self.waiting)
                if seen > MOST_TEXT:
                    raise Refused("broken")
                self.more(until)
            answer = json.loads(self.waiting[:end])
            del self.waiting[:end + 1]
            size = answer.pop("bytes", None) if isinstance(answer, dict) else None
            if type(size) is not int or size not in (0, expected):
                raise Refused("broken")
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

    def __init__(self, file, folder, origin, tag):
        self.file = file
        # Where the file is, and how it was when it was opened.
        self.origin, self.tag = origin, tag
        self.written = self.state()
        self.sandbox = Sandbox(file)
        self.folder = tempfile.mkdtemp(dir=folder)
        self.password = None
        self.pages = []
        # What was changed in the document, one after the other, as "fill" has it. It is kept here, since a
        # sandbox that is ended loses it.
        self.changes = []
        # A sandbox with the document as it is with all that is on its pages drawn into them, once that is asked for.
        self.flat = None
        self.drawn = 0

    def ask(self, request, expected=0):
        """Asks the sandbox, a new one that opens the file first when the last one was ended."""
        begun = self.sandbox.process is not None
        try:
            if not begun and request["do"] != "open":
                self.begin(self.sandbox, for_poppler(self.changes))
            answer, data = self.sandbox.ask(request, expected)
        except Refused:
            self.sandbox.stop()
            raise
        if "problem" in answer:
            raise Refused("password" if answer["problem"] == "password" else "broken")
        return answer, data

    def begin(self, sandbox, changes):
        """Opens the document in a sandbox and changes it."""
        answer, _ = sandbox.ask({"do": "open", "password": self.password})
        if changes and "problem" not in answer:
            answer, _ = sandbox.ask({"do": "fill", "changes": changes})
        if "problem" in answer:
            raise Refused("broken")

    def answer(self, request):
        """Returns the answer to a request of the program."""
        name = request["do"]
        if name == "drop":
            try:
                os.unlink(os.path.join(self.folder, f"{int(request['picture'])}.bmp"))
            except FileNotFoundError:
                pass
            return {}
        if name == "open":
            return self.open(request.get("password") or None, request.get("changes"), request.get("state"))
        if name == "fill":
            return self.fill(request["changes"])
        if name == "signed":
            return self.signed()
        if name == "save":
            return self.save(request)
        page = request["page"]
        if not isinstance(page, int) or not 0 <= page < len(self.pages):
            raise Refused("broken")
        return getattr(self, name)(page, request)

    def open(self, password, changes=None, state=None):
        """Opens the document, with a password when it is not None, and changes it."""
        now = json.dumps([self.tag, *self.written])
        self.forget_flat()
        if state not in (None, now):
            raise Refused("altered")
        answer, _ = self.ask({"do": "open", "password": password})
        self.pages = sizes(answer)
        self.password = password
        self.changes = []
        if changes:
            self.fill(changes)
        return {"pages": self.pages, "title": text(answer.get("title")), "state": now}

    def draw(self, page, request):
        """Writes a page as a picture."""
        width, height = (int(number(request[side], 1, 65535)) for side in ("width", "height"))
        if width * height > MOST_SHOWN:
            raise Refused("broken")
        _, data = self.ask({"do": "draw", "page": page, "width": width, "height": height}, width * height * 4)
        if len(data) != width * height * 4:
            raise Refused("broken")
        self.drawn += 1
        path = os.path.join(self.folder, f"{self.drawn}.bmp")
        try:
            with open(path, "xb") as file:
                # A picture as plain points, from the top row down.
                file.write(struct.pack("<2sIHHI", b"BM", 54 + len(data), 0, 0, 54))
                file.write(struct.pack("<IiiHHIIiiII", 40, width, -height, 1, 32, 0, len(data), 2835, 2835, 0, 0))
                file.write(data)
        except OSError as error:
            # The folder is in memory, and it is full.
            if os.path.exists(path):
                os.unlink(path)
            raise Refused("broken") from error
        return {"picture": self.drawn, "file": path}

    def links(self, page, request):
        """Returns the links of a page."""
        answer, _ = self.ask({"do": "links", "page": page})
        if not isinstance(answer.get("links"), list) or len(answer["links"]) > MOST_AREAS:
            raise Refused("broken")
        return {"links": [link(entry, len(self.pages)) for entry in answer["links"]]}

    def select(self, page, request):
        """Returns the text between two places of a page, and where it is."""
        answer, _ = self.ask({"do": "select", "page": page, "start": request["start"], "end": request["end"],
                              "style": request["style"]})
        return {"text": text(answer.get("text")), "areas": areas(answer.get("areas"))}

    def find(self, page, request):
        """Returns the places where a text is on a page."""
        asked = {"do": "find", "page": page, "text": request["text"]}
        answer = self.ask_flat(asked) if request.get("all") else self.ask(asked)[0]
        if not isinstance(answer.get("places"), list) or len(answer["places"]) > MOST_AREAS:
            raise Refused("broken")
        return {"places": [areas(place) for place in answer["places"]], "more": answer.get("more") is not False}

    def ask_flat(self, request):
        """Asks about the document as it is when it is redacted, with its form and its marks drawn into the pages."""
        try:
            if not self.flat:
                with tempfile.TemporaryDirectory(prefix="mgem-pdf-", dir="/var/tmp") as folder:
                    with self.filled(folder) or open(self.file, "rb", closefd=False) as old:
                        most = 2 * os.fstat(old.fileno()).st_size + 50_000_000
                        # It is kept open for a sandbox that is begun again.
                        self.flat_file = self.poured(self.rewriter(old.fileno()), {"flat": True}, most,
                                                     os.path.join(folder, "flat.pdf"))
                    self.flat = Sandbox(self.flat_file.fileno())
                    self.begin(self.flat, [])
            answer, _ = self.flat.ask(request)
        except OSError as error:
            self.forget_flat()
            raise Refused("broken") from error
        except Refused:
            self.forget_flat()
            raise
        if "problem" in answer:
            raise Refused("broken")
        return answer

    def forget_flat(self):
        """Ends the sandbox of ask_flat, whose document is not as it is now."""
        if self.flat:
            self.flat.end()
            self.flat_file.close()
            self.flat = None

    def fields(self, page, request):
        """Returns the fields of the form on a page."""
        answer, _ = self.ask({"do": "fields", "page": page})
        if not isinstance(answer.get("fields"), list) or len(answer["fields"]) > MOST_FIELDS:
            raise Refused("broken")
        return {"fields": [field(entry) for entry in answer["fields"]]}

    def marks(self, page, request):
        """Returns the marks on a page."""
        return {"marks": self.marks_of(page, self.ask)}

    @staticmethod
    def marks_of(page, ask):
        """Returns the marks on a page, from whatever answers such questions."""
        found = ask({"do": "marks", "page": page})[0].get("marks")
        if not isinstance(found, list) or len(found) > MOST_AREAS:
            raise Refused("broken")
        return [mark(entry) for entry in found]

    def fill(self, changes):
        """Changes the document. What was changed before stays so when that goes wrong."""
        if len(changes) > MOST_CHANGES:
            raise Refused("broken")
        changes = [change(entry, len(self.pages)) for entry in changes]
        before, after = for_poppler(self.changes), for_poppler(changes)
        if after != before:
            self.forget_flat()
        known = len(before)
        try:
            if after[:known] == before:
                self.ask({"do": "fill", "changes": after[known:]})
            else:
                # Not every field can be put back to what it was, such as a round button that was off.
                self.ask({"do": "open", "password": self.password})
                self.ask({"do": "fill", "changes": after})
        except Refused:
            # A part of it may be done. The next sandbox begins with what was there before.
            self.sandbox.stop()
            raise
        self.changes = changes
        return {}

    def state(self):
        """Returns what changes when something is written into the open file."""
        facts = os.fstat(self.file)
        return facts.st_size, facts.st_mtime_ns

    def unaltered(self):
        """Refuses to go on when the open file is not as it was. One that was put in its place does not matter."""
        if self.state() != self.written:
            raise Refused("altered")

    @staticmethod
    def rewriter(file, pictures=None):
        """Returns a sandbox for rewrite.py, with room for copies of the file and for its objects as JSON, which are far
        longer."""
        return Sandbox(file, "rewrite.py", room=min(10 * os.fstat(file).st_size + 200_000_000, MOST_MEMORY),
                       pictures=pictures)

    def told(self, file, request, most):
        """Returns what rewrite.py tells of a file."""
        try:
            answer = json.loads(b"".join(self.rewriter(file).pour({"password": self.password, **request}, most)))
        except (ValueError, RecursionError) as error:
            raise Refused("broken") from error
        if not isinstance(answer, dict):
            raise Refused("broken")
        return answer

    def signed(self):
        """Returns whether the document is signed."""
        return {"signed": self.told(self.file, {}, 1000).get("signed") is True}

    def save(self, request):
        """Writes the document as a file, with what was changed and its pages in another order."""
        pages, how, file = request.get("pages"), request["how"], Gio.File.new_for_uri(request["uri"])
        if pages is not None:
            known = {page for page, turn in pages if 0 <= page < len(self.pages) and turn in (0, 90, 180, 270)}
            if not pages or len(known) != len(pages):
                raise Refused("broken")
        black = blackening(self.changes)
        if pages is None and not self.changes or how not in ("new", "unchanged", "any"):
            raise Refused("broken")
        # It can be named in another way, by a link.
        place, own = (os.path.realpath(one.get_path() or one.get_uri()) for one in (file, self.origin))
        own_file = place == own
        # Told at once, and not after the work. What was redacted would be gone for good from the only copy.
        if black and not own_file:
            with contextlib.suppress(OSError):
                # By another name of the same file.
                own_file = os.path.samestat(os.stat(place), os.fstat(self.file))
        if how == "new" and file.query_exists() or black and own_file:
            raise Refused("exists", own=own_file, target=place if os.path.islink(file.get_path() or "") else "")
        if how == "unchanged":
            how = self.tag if own_file else "any"
        self.unaltered()
        try:
            # On the disk, as it can be large.
            with tempfile.TemporaryDirectory(prefix="mgem-pdf-", dir="/var/tmp") as folder:
                with self.written_anew(folder, pages, black) as new:
                    self.unaltered()
                    data = memoryview(mmap.mmap(new.fileno(), 0, access=mmap.ACCESS_READ))
                # The copy of a private document is private too.
                mode = 0o666 & os.fstat(self.file).st_mode
                Ending.hold(lambda: saving.save(file, how, data, mode))
        except saving.NotSaved as error:
            raise Refused(str(error)) from error
        except OSError as error:
            raise Refused("full" if error.errno in (errno.ENOSPC, errno.EDQUOT) else "failed") from error
        return {"path": file.get_path() or ""}

    def written_anew(self, folder, pages, black):
        """Returns the new document as an open file in the folder, with these areas of its pages black. The changes
        come first, since fields and marks are counted by the page that they are on."""
        new = self.filled(folder)
        if pages is None and (black or not new):
            pages = [[page, 0] for page in range(len(self.pages))]
        if black:
            with new or open(self.file, "rb", closefd=False) as old:
                return self.redacted(old.fileno(), folder, pages, black)
        if pages is not None:
            with new or open(self.file, "rb", closefd=False) as old:
                most = 2 * os.fstat(old.fileno()).st_size + 50_000_000
                new = self.poured(self.rewriter(old.fileno()), {"pages": pages}, most,
                                  os.path.join(folder, "new.pdf"))
            self.check(new, pages)
        return new

    def filled(self, folder):
        """Returns the document with what was filled in and marked as an open file in the folder, or None when there is
        nothing of that."""
        changes = for_poppler(self.changes)
        if not changes:
            return None
        most = 2 * os.fstat(self.file).st_size + 50_000_000
        new = self.poured(Sandbox(self.file, "inside.py", "write", room=most), {"changes": changes}, most,
                          os.path.join(folder, "filled.pdf"))
        if not self.continued(new):
            raise Refused("broken")
        self.check(new, [[page, 0] for page in range(len(self.pages))], changes)
        return new

    def redacted(self, old, folder, pages, black):
        """Returns a new document as an open file in the folder, of which nothing is left where it is black."""
        hidden = self.told(old, {"hidden": True}, MOST_TEXT).get("hidden")
        if not isinstance(hidden, list):
            raise Refused("broken")
        becoming = black.keys() | {int(number(page, 0, len(self.pages) - 1)) for page in hidden}
        becoming &= {page for page, _ in pages}
        drawn = os.path.join(folder, "pictures")
        os.mkdir(drawn)
        pictures = []
        for page in sorted(becoming):
            pictures.append(self.pictured(old, drawn, page, black.get(page, ())))
            if sum(entry.stat().st_size for entry in os.scandir(drawn)) > MOST_PICTURES:
                raise Refused("large")
        size = os.fstat(old).st_size
        most = 2 * size + sum(entry.stat().st_size for entry in os.scandir(drawn)) + 50_000_000
        new = self.poured(self.rewriter(old, drawn), {"pages": pages, "pictures": pictures}, most,
                          os.path.join(folder, "new.pdf"))
        self.check(new, pages, pictures=[at for at, (page, _) in enumerate(pages) if page in becoming])
        return new

    def pictured(self, file, folder, page, black):
        """Writes a page as a picture for rewrite.py, with these areas black, and returns what it is to know of it. The
        black is put in here and not in the sandbox."""
        shown = self.pages[page]
        sharp = min(SHARP, math.sqrt(MOST_SHOWN / (shown[0] * shown[1])), 60_000 / max(shown))
        size = [max(1, math.floor(side * sharp)) for side in shown]
        sandbox = Sandbox(file)
        try:
            answer, _ = sandbox.ask({"do": "open", "password": self.password})
            if "problem" not in answer:
                answer, data = sandbox.ask({"do": "draw", "page": page, "width": size[0], "height": size[1],
                                            "signs": False}, size[0] * size[1] * 4)
            if "problem" in answer or len(data) != size[0] * size[1] * 4:
                raise Refused("broken")
        finally:
            sandbox.end()
        with open(os.path.join(folder, str(page)), "xb") as picture:
            picture.write(zlib.compress(blackened(data, size, shown, black)))
        return [page, *shown, *size]

    def poured(self, sandbox, request, most, path):
        """Writes what comes out of a sandbox to a new file, and returns that open."""
        with open(path, "xb") as new:
            for data in sandbox.pour({"password": self.password, **request}, most):
                new.write(data)
        return open(path, "rb")

    def continued(self, new):
        """Returns whether a file is the document as it was with more after it, up to the mark at the end of a PDF.
        poppler writes it so, and nothing in the sandbox is to be believed for that."""
        size, piece = os.fstat(self.file).st_size, 1 << 20
        return all(os.pread(self.file, min(piece, size - at), at) == os.pread(new.fileno(), min(piece, size - at), at)
                   for at in range(0, size, piece)) \
            and os.pread(new.fileno(), 32, max(size, os.fstat(new.fileno()).st_size - 32)).rstrip().endswith(b"%%EOF")

    def check(self, file, pages, changes=(), pictures=None):
        """Reads the new document, which is to have the pages that were asked for, the password, and the same as
        here in the fields and on the pages that were changed. One with pictures at these places is to have nothing else
        there, and nothing of the document besides its pages."""
        sandbox = Sandbox(file.fileno())
        try:
            if self.password is not None:
                answer, _ = sandbox.ask({"do": "open", "password": None})
                if answer.get("problem") != "password":
                    raise Refused("broken")
            answer, _ = sandbox.ask({"do": "open", "password": self.password})
            found = sizes(answer)
            fields, marked = touched(changes)
            if fields:
                asked = {"do": "filled", "fields": fields}
                values = sandbox.ask(asked)[0].get("values")
                if values is None or values != self.ask(asked)[0].get("values"):
                    raise Refused("broken")
            there = {page: self.marks_of(page, sandbox.ask) for page in marked}
            if not all(alike(marks, self.marks_of(page, self.ask)) for page, marks in there.items()):
                raise Refused("broken")
            if pictures is not None and sandbox.ask({"do": "traces", "pages": pictures})[0].get("traces") != []:
                raise Refused("broken")
            # Both could have left out the same.
            if not {*words(changes)} <= {one["text"] for marks in there.values() for one in marks}:
                raise Refused("broken")
        finally:
            sandbox.end()
        if len(found) != len(pages):
            raise Refused("broken")
        for size, (page, turn) in zip(found, pages):
            wanted = self.pages[page][::-1] if turn % 180 else self.pages[page]
            # One that poppler could not read before either has the size of a letter, however it is turned.
            if not size == self.pages[page] == [612, 792] and any(abs(a - b) > 1 for a, b in zip(size, wanted)):
                raise Refused("broken")


def clear():
    """Removes what a save of ours left behind when it was killed. One that is still at work is not that old."""
    for folder in glob.glob("/var/tmp/mgem-pdf-*"):
        with contextlib.suppress(OSError):
            facts = os.lstat(folder)
            if stat.S_ISDIR(facts.st_mode) and facts.st_uid == os.getuid() and facts.st_mtime < time.time() - 3600:
                shutil.rmtree(folder, ignore_errors=True)


def main(path, folder):
    """Answers until there are no more requests."""
    resource.setrlimit(resource.RLIMIT_CORE, (0, 0))
    # The window ends it so. What is below is still to be cleared away then.
    signal.signal(signal.SIGTERM, Ending.told)
    clear()
    reader, problem = None, "missing"
    try:
        origin = Gio.File.new_for_path(path)
        # Before it is opened, so that a change in between is noticed.
        tag = saving.tag_of(origin)
        # Not waiting for a pipe that nobody writes to.
        file = os.open(path, os.O_RDONLY | os.O_CLOEXEC | os.O_NONBLOCK)
        if stat.S_ISREG(os.fstat(file).st_mode):
            problem = "sandbox"
            if os.access("/usr/bin/bwrap", os.X_OK):
                reader = Reader(file, folder, origin, tag)
    except (OSError, GLib.Error) as error:
        print(error, file=sys.stderr)
    try:
        for line in sys.stdin:
            try:
                answer = reader.answer(json.loads(line)) if reader else {"problem": problem}
            except Refused as refused:
                answer = {"problem": str(refused), **refused.more}
            print(json.dumps(answer), flush=True)
    finally:
        if reader:
            reader.sandbox.stop()
            reader.forget_flat()
            shutil.rmtree(reader.folder, ignore_errors=True)


if __name__ == "__main__":
    main(*sys.argv[1:])
