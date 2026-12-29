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
        the notes on a page, the "highlight", "underline" and "strikeout" of its text, which can have words too, and
        "ink" for what was drawn by hand.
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
        {"mark": "ink", "page": 0, "area": [x, y, width, height], "strokes": [[[x, y], ...], ...], "line": 1.5}
            for a drawing in that area, by a pen that is so wide. The places in its strokes are parts of the area,
            from 0 to 1, and each stroke has two or more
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
    {"do": "signatures"}   {"signatures": [{"state": "unchanged", "later": false, ...}, ...]}
        the signatures in the file as it was opened, checked, the oldest first. The "state" is "unchanged" when what was
        signed is as it was, "altered" when it is not, or "unchecked" when that cannot be told. With "later" something
        was added to the file after the signature. "time" is when it was made, by the clock of who made it, or empty.
        Only one that is "unchanged" has the "signer" with "name", "firm" and "mail", the name of the "issuer" of the
        certificate, and as "trust" whether this computer knows that issuer: "trusted", "expired" when it does and
        the certificate is not valid today, or "unknown". Whether a certificate was taken back is not looked up
    {"do": "signable"}   {"signed": true, "unseen": {"print": [2], "script": []}}
        as "signed", and what the document holds that is not shown here, by its kind as rewrite.py tells it, each with
        the pages where it is, or none when it belongs to the whole document. The problem is "locked" when the document
        has a password or limits, which are not signed here, "forbidden" when these or someone who signed it do not
        allow another signature, "noteless" when they allow one without the notes and marks that are not saved yet,
        "unclear" when something in it only looks like a signature, "damaged" when it is not written as a PDF is to be,
        or "room" when there was none on the disk for a copy of it. All that is shown is that copy, and nothing else is
        signed
    {"do": "identity", "path": "...", "password": "..."}   {"signer": {...}, "issuer": "...", "trust": "trusted", ...}
        whose certificate is in a .p12 or .pfx file, as "signatures" tells it, with the times when it "begins" and
        "ends" and its "certificate", which tells it from others. The problem is "wrong" for the password, "nokey"
        for a file without a key and its certificate, "unread" for one that cannot be read, "expired" or "early" when
        it is not valid today, "unfit" when it is not for signing by a person, and "unusable" when nothing can be signed
        with it. "lines" is what is seen of a signature by it, but for the time, which goes on
    {"do": "save", "pages": [[page, turn], ...], "uri": "...", "how": "new"}   {"path": "..."}
        writes a PDF with these changes and with these pages in this order, each turned to the right
        by 0, 90, 180 or 270 degrees. Without "pages" they stay as they are. "how" is "new" for a file that
        is not there yet, "unchanged" to replace one unless it is the file that was opened and has changed since,
        and "any" to replace it in any case. "path" is empty for a file in a place that has none. With the
        problem "exists" comes whether it is the "own" file that was opened, and as "target" what it leads to
        when it is a link
        With "sign" as {"path": "...", "password": "...", "certificate": "...", "seen": ...} the new file is signed with
        that certificate, as "identity" told it. It is never saved over the file that was opened, and "pages" cannot be
        changed with it. All of the document as it was is in it, with the signature after that. "seen" is null, or
        {"page": 0, "area": [...], "words": [...], "ink": ...} for a place on a page where the signature is seen, with
        the area in it for the name and the time, and null or a drawing with "area", "strokes" and "line", as in
        "fill".
        Besides the problems of "signable" and "identity" there are "swapped" when the certificate is another one by
        then, "unseen" when nothing would be seen of the signature in that place, and "unsigned" when what came out does
        not hold or anything else in the document would be changed.
        Before the answer to this come lines {"done": 0.4} with how much of the work is done. It is given up by
        {"do": "stop"}, which has no answer of its own: the problem is "stopped" then. After {"done": 1.0} it is too
        late for that

Places are in points from the upper left corner of the page. An answer with a "problem" says what
went wrong: "password" for a missing or wrong one, "broken", "slow", "missing" for a file that
cannot be read, or "sandbox" when there is none. There is no reading without the sandbox. For a file that
was not saved it can also be "exists", "changed", "denied", "kind", "full", "large" or "failed", and "altered" when
another program has written into the document itself, so that its pages may not be those that were seen."""
import contextlib
import errno
import hashlib
import json
import mmap
import os
import resource
import select
import shutil
import signal
import stat
import struct
import sys
import tempfile
import time
import zlib

from gi.repository import Gio, GLib

HERE = os.path.dirname(os.path.abspath(__file__))
# Python leaves out the folder of a script with -I.
sys.path[:0] = [HERE, os.path.join(HERE, "../Files")]
sys.dont_write_bytecode = True
import saving  # noqa: E402
from answers import (MOST_AREAS, MOST_CHANGES, MOST_NOTE, alike, areas, change, field, link, mark, number,  # noqa: E402
                     sizes, text)
from copies import Own, clear  # noqa: E402
from pictures import MOST_SHOWN, PAIRS, Comparison, blackened, pictured  # noqa: E402
from sandbox import MOST_MEMORY, MOST_TEXT, Refused, Sandbox  # noqa: E402
from signed import SignedFile  # noqa: E402
from signing import COMPARED, lines, look_at, sign, signable  # noqa: E402

# What reads the document in the sandbox.
INSIDE = os.path.join(HERE, "inside.py")
# Bytes for all pictures of pages in a new document.
MOST_PICTURES = 1_000_000_000
MOST_FIELDS = 5_000
# The request that gives up what is being done.
STOP = {"do": "stop"}


class Requests:
    """The lines of the input, and what is said to the other side while one of them is worked on."""

    def __init__(self):
        # Those that have come and are not worked on yet, and the beginning of the next.
        self.waiting, self.begun = [], b""

    def __iter__(self):
        """Yields each request that has an answer."""
        while self.waiting or self.taken():
            # A stop can come when the work that it was for is just done.
            if self.waiting and (request := self.waiting.pop(0)) != STOP:
                yield request

    def taken(self):
        """Takes what has come, and waits for it if there is nothing. Returns False at the end of the input."""
        # Not by sys.stdin, which can hold a line back that select() then does not tell of.
        data = os.read(sys.stdin.fileno(), 1 << 16)
        *whole, self.begun = (self.begun + data).split(b"\n")
        self.waiting += map(json.loads, whole)
        return bool(data)

    def step(self, part):
        """Tells how far the work is, and gives it up when that was asked for."""
        print(json.dumps({"done": round(part, 3)}), flush=True)
        while select.select([sys.stdin], [], [], 0)[0] and self.taken():
            pass
        if STOP in self.waiting:
            self.waiting.remove(STOP)
            raise Refused("stopped")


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


class Reader:
    """Answers the requests, and begins again after one that went wrong."""

    def __init__(self, file, folder, origin, tag, step):
        self.file = file
        # Called with the part of long work that is done. It ends the work by what it raises.
        self.step = step
        # Where the file is, and how it was when it was opened.
        self.origin, self.tag = origin, tag
        self.written = self.state()
        self.folder = tempfile.mkdtemp(dir=folder)
        # A copy of the file, or None when there is no room for it. All that is shown, checked and signed is this one,
        # as another program can write something else into the file at any time and put it back.
        self.own = None
        try:
            with contextlib.suppress(OSError):
                self.own = Own(file)
            self.signed = SignedFile(self.own.file, self.own.folder) if self.own else SignedFile(file, self.folder)
            self.sandbox = Sandbox(self.signed.shown, INSIDE)
        except BaseException:
            # Nobody else knows of it yet.
            self.clear_away()
            raise
        self.password = None
        self.pages = []
        # What was changed in the document, one after the other, as "fill" has it. It is kept here, since a
        # sandbox that is ended loses it.
        self.changes = []
        # A sandbox with the document as it is with all that is on its pages drawn into them, once that is asked for.
        self.flat = None
        self.drawn = 0

    def clear_away(self):
        """Removes the pictures and the copy of the file."""
        shutil.rmtree(self.folder, ignore_errors=True)
        if self.own:
            self.own.end()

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
            return {"signed": bool(self.signed.found)}
        if name == "signatures":
            self.unaltered()
            found = self.signed.checked(self.password)
            self.unaltered()
            return {"signatures": found}
        if name == "signable":
            return {"unseen": self.signable(blackening(self.changes)), "signed": bool(self.signed.found)}
        if name == "identity":
            found = look_at(request["path"], request["password"])[0]
            return {**found, "lines": lines(found, time.localtime())}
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
                    with self.filled(folder) or open(self.signed.shown, "rb", closefd=False) as old:
                        most = 2 * os.fstat(old.fileno()).st_size + 50_000_000
                        # It is kept open for a sandbox that is begun again.
                        self.flat_file = self.poured(self.rewriter(old.fileno()), {"flat": True}, most,
                                                     os.path.join(folder, "flat.pdf"))
                    self.flat = Sandbox(self.flat_file.fileno(), INSIDE)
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
        return Sandbox(file, os.path.join(HERE, "rewrite.py"),
                       room=min(10 * os.fstat(file).st_size + 200_000_000, MOST_MEMORY),
                       beside={"pictures": pictures} if pictures else None)

    def save(self, request):
        """Writes the document as a file, with what was changed and its pages in another order."""
        pages, how, file = request.get("pages"), request["how"], Gio.File.new_for_uri(request["uri"])
        wish = request.get("sign")
        if wish and pages is not None:
            raise Refused("broken")
        if pages is not None:
            known = {page for page, turn in pages if 0 <= page < len(self.pages) and turn in (0, 90, 180, 270)}
            if not pages or len(known) != len(pages):
                raise Refused("broken")
        black = blackening(self.changes)
        if pages is None and not self.changes and not wish or how not in ("new", "unchanged", "any"):
            raise Refused("broken")
        # It can be named in another way, by a link.
        place, own = (os.path.realpath(one.get_path() or one.get_uri()) for one in (file, self.origin))
        own_file = place == own
        # Told at once, and not after the work. What was redacted would be gone for good from the only copy, and a
        # document stays as it was before it was signed.
        other = black or wish
        if other and not own_file:
            with contextlib.suppress(OSError):
                # By another name of the same file.
                own_file = os.path.samestat(os.stat(place), os.fstat(self.file))
        if how == "new" and file.query_exists() or other and own_file:
            raise Refused("exists", own=own_file, target=place if os.path.islink(file.get_path() or "") else "")
        if how == "unchanged":
            how = self.tag if own_file else "any"
        self.unaltered()
        try:
            # On the disk, as it can be large.
            with tempfile.TemporaryDirectory(prefix="mgem-pdf-", dir="/var/tmp") as folder:
                with self.signed_anew(folder, black, wish) if wish else self.written_anew(folder, pages, black) as new:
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

    def signed_anew(self, folder, black, wish):
        """Returns the document as it is with its changes, and signed, as an open file in the folder."""
        # Told before the work. What was signed before stays as it was then.
        self.signable(black)
        # Whatever its time says. It would not be signed as it is now, and the person has to know.
        if self.digest() != self.signed.digest:
            raise Refused("altered")
        with self.written_anew(folder, None, black) if black or for_poppler(self.changes) \
                else open(self.signed.file, "rb", closefd=False) as old:
            return sign(old.fileno(), folder, self.password, wish, self.pages,
                        lambda new, seen: self.same(new, black, seen), self.step)

    def signable(self, black):
        """Refuses a document that cannot be signed with its changes, and returns what it holds that is not shown. A
        redacted one holds nothing of that, nor of what others have signed."""
        if not self.own:
            raise Refused("room")
        if black:
            return {}
        return signable(self.signed, self.password,
                        any(isinstance(one, dict) for one in for_poppler(self.changes)))

    def digest(self):
        """Returns the SHA-256 of as much of the file as there was when it was opened."""
        found, size, piece = hashlib.sha256(), self.written[0], 1 << 20
        for at in range(0, size, piece):
            found.update(os.pread(self.file, min(piece, size - at), at))
        return found.hexdigest()

    def same(self, new, black, seen):
        """Refuses a new document whose pages do not look like those that are shown, with these areas black. It tells
        how far it is, and is given up when that is asked for."""
        changes, count = for_poppler(self.changes), min(PAIRS, len(self.pages))
        # The sandbox that the window is shown from is one of them, and the others are begun as it was.
        self.ask({"do": "links", "page": 0})
        olds = [Sandbox(self.signed.shown, INSIDE) for _ in range(count - 1)]
        news = [Sandbox(new, INSIDE) for _ in range(count)]
        try:
            for sandbox in olds:
                self.begin(sandbox, changes)
            for sandbox in news:
                found = sizes(sandbox.ask({"do": "open", "password": self.password})[0])
                if len(found) != len(self.pages) or any(abs(one - other) > 1 for pair in zip(found, self.pages)
                                                        for one, other in zip(*pair)):
                    raise Refused("unsigned")
            Comparison(list(zip([self.sandbox, *olds], news)), self.pages, black, seen).run(
                lambda part: self.step(COMPARED * part))
        except BaseException:
            self.sandbox.stop()
            raise
        finally:
            for sandbox in olds + news:
                sandbox.end()

    def written_anew(self, folder, pages, black):
        """Returns the new document as an open file in the folder, with these areas of its pages black. The changes
        come first, since fields and marks are counted by the page that they are on."""
        new = self.filled(folder)
        if pages is None and (black or not new):
            pages = [[page, 0] for page in range(len(self.pages))]
        if black:
            with new or open(self.signed.shown, "rb", closefd=False) as old:
                return self.redacted(old.fileno(), folder, pages, black)
        if pages is not None:
            with new or open(self.signed.shown, "rb", closefd=False) as old:
                most = 2 * os.fstat(old.fileno()).st_size + 50_000_000
                new = self.poured(self.rewriter(old.fileno()), {"pages": pages}, most,
                                  os.path.join(folder, "new.pdf"))
            self.check(new, pages)
        elif self.signed.shown != self.signed.file:
            self.signed.with_digits(new)
        return new

    def filled(self, folder):
        """Returns the document with what was filled in and marked as an open file in the folder, or None when there is
        nothing of that."""
        changes = for_poppler(self.changes)
        if not changes:
            return None
        most = 2 * os.fstat(self.signed.shown).st_size + 50_000_000
        new = self.poured(Sandbox(self.signed.shown, INSIDE, "write", room=most), {"changes": changes}, most,
                          os.path.join(folder, "filled.pdf"))
        if not self.continued(new):
            raise Refused("broken")
        self.check(new, [[page, 0] for page in range(len(self.pages))], changes)
        return new

    def redacted(self, old, folder, pages, black):
        """Returns a new document as an open file in the folder, of which nothing is left where it is black."""
        hidden = self.rewriter(old).told({"password": self.password, "hidden": True}, MOST_TEXT).get("hidden")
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
        size = pictured(shown)
        sandbox = Sandbox(file, INSIDE)
        try:
            answer, _ = sandbox.ask({"do": "open", "password": self.password})
            if "problem" not in answer:
                answer, data = sandbox.ask({"do": "draw", "page": page, "width": size[0], "height": size[1],
                                            "signs": False}, size[0] * size[1] * 4)
            if "problem" in answer or len(data) != size[0] * size[1] * 4:
                raise Refused("broken")
        finally:
            sandbox.end()
        points, plain = blackened(data, size, shown, black), bytearray(size[0] * size[1] * 3)
        for to, by in enumerate((2, 1, 0)):
            plain[to::3] = points[by::4]
        with open(os.path.join(folder, str(page)), "xb") as picture:
            picture.write(zlib.compress(plain))
        return [page, *shown, *size]

    def poured(self, sandbox, request, most, path):
        """Writes what comes out of a sandbox to a new file, and returns that open."""
        with open(path, "xb") as new:
            for data in sandbox.pour({"password": self.password, **request}, most):
                new.write(data)
        return open(path, "rb")

    def continued(self, new):
        """Returns whether a file is the document as it is shown with more after it, up to the mark at the end of a PDF.
        poppler writes it so, and nothing in the sandbox is to be believed for that."""
        old, piece = self.signed.shown, 1 << 20
        size = os.fstat(old).st_size
        return all(os.pread(old, min(piece, size - at), at) == os.pread(new.fileno(), min(piece, size - at), at)
                   for at in range(0, size, piece)) \
            and os.pread(new.fileno(), 32, max(size, os.fstat(new.fileno()).st_size - 32)).rstrip().endswith(b"%%EOF")

    def check(self, file, pages, changes=(), pictures=None):
        """Reads the new document, which is to have the pages that were asked for, the password, and the same as
        here in the fields and on the pages that were changed. One with pictures at these places is to have nothing else
        there, and nothing of the document besides its pages."""
        sandbox = Sandbox(file.fileno(), INSIDE)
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


def main(path, folder):
    """Answers until there are no more requests."""
    resource.setrlimit(resource.RLIMIT_CORE, (0, 0))
    # The window ends it so. What is below is still to be cleared away then.
    signal.signal(signal.SIGTERM, Ending.told)
    clear()
    reader, problem, requests = None, "missing", Requests()
    try:
        origin = Gio.File.new_for_path(path)
        # Before it is opened, so that a change in between is noticed.
        tag = saving.tag_of(origin)
        # Not waiting for a pipe that nobody writes to.
        file = os.open(path, os.O_RDONLY | os.O_CLOEXEC | os.O_NONBLOCK)
        if stat.S_ISREG(os.fstat(file).st_mode):
            problem = "sandbox"
            if os.access("/usr/bin/bwrap", os.X_OK):
                reader = Reader(file, folder, origin, tag, requests.step)
    except (OSError, GLib.Error) as error:
        print(error, file=sys.stderr)
    try:
        for request in requests:
            try:
                answer = reader.answer(request) if reader else {"problem": problem}
            except Refused as refused:
                answer = {"problem": str(refused), **refused.more}
            print(json.dumps(answer), flush=True)
            # The next one can be long in coming, and there may be a password in this one.
            del request
    finally:
        if reader:
            reader.sandbox.stop()
            reader.forget_flat()
            reader.clear_away()


if __name__ == "__main__":
    main(*sys.argv[1:])
