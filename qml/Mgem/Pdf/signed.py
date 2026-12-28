# SPDX-License-Identifier: GPL-3.0-or-later
"""Finds the signatures in a PDF by its bytes alone, and has them checked by signatures.py in a sandbox."""
import contextlib
import errno
import os
import re

from answers import moment, signature
from sandbox import MOST_MEMORY, MOST_TEXT, PATIENCE, Refused, Sandbox

# Signatures in one document that are checked, digits of one, and bytes looked at on either side of these.
MOST_SIGNATURES = 100
MOST_DIGITS = 1_000_000
MOST_AROUND = 50_000
# The table of the objects of a PDF, or the object that it is in.
TABLE = re.compile(rb"xref\b|\d+[\0\s]+\d+[\0\s]+obj\b")
# What a reader of a PDF passes over, and the end of a part of it, that says where its table is.
NOTHING = re.compile(rb"(?:[\0\s]|%[^\r\n]*[\r\n])*")
LEADS = re.compile(rb"startxref\s+(\d{1,15})\s+%%EOF\s*")
# How a signature is written in the file: the parts that it is for, its kind and its time.
RANGE = re.compile(rb"/ByteRange\s*\[\s*(\d{1,15})\s+(\d{1,15})\s+(\d{1,15})\s+(\d{1,15})\s*\]")
KIND = re.compile(rb"/SubFilter\s*(/[\w.]+)")
WRITTEN = re.compile(rb"/M\s*\(([ -'*-~]+)\)")
# The kinds of signature that are checked, which are made in the same way.
KINDS = ("/adbe.pkcs7.detached", "/ETSI.CAdES.detached")
# The issuers of certificates that this computer trusts for mail between people. There is no list for documents.
ISSUERS = "/etc/pki/ca-trust/extracted/pem/email-ca-bundle.pem"


class SignedFile:
    """An open PDF and what it has of signatures, if any."""

    def __init__(self, file, folder):
        self.file = file
        # Where a copy can be made.
        self.folder = folder
        self.found = self.signings()
        # The file that is to be shown, printed and saved.
        self.shown = self.without_digits()

    def signings(self):
        """Returns what the file has of signatures, in the order of the places where they end: for each its "range" as
        end_of() wants it, that "end", or 0 when it is none, whether it is "clear" that this is what was signed, and
        its "kind" and "time" as they are written there.
        A signature names its own place in the file, so this cannot be packed. It is looked for in the bytes of the
        file, as a program that reads the PDF could be led astray by it, and later parts of the file can hide it. Of
        more than MOST_SIGNATURES one too many is told, and none is clear."""
        size, piece, found = os.fstat(self.file).st_size, 1 << 20, []
        for at in range(0, size, piece):
            data = os.pread(self.file, piece + 200, at)
            place = data.find(b"/ByteRange")
            while 0 <= place < piece and len(found) <= MOST_SIGNATURES:
                fits = RANGE.match(data, place)
                found.append([int(side) for side in fits.groups()] if fits else None)
                place = data.find(b"/ByteRange", place + 1)
        covered = [signed[1] + signed[3] for signed in found if signed]
        # One that cannot be read could be the one that tells of a trick.
        clear, answers = len(covered) == len(found) <= MOST_SIGNATURES, []
        for signed in found:
            end = self.end_of(signed) if signed else 0
            around = self.around(signed) if end else b""
            kind, time_of = (one.search(around) for one in (KIND, WRITTEN))
            # The same bytes are signed wherever the digits stand, and a document can be made so that it reads otherwise
            # once they are moved. The range that the signer's program wrote is still in it then, and covers as much.
            alone = end and covered.count(signed[1] + signed[3]) == 1
            answers.append({"range": signed, "end": end, "clear": bool(clear and alone and self.in_place(signed)),
                            "kind": kind[1].decode() if kind else "", "time": time_of[1].decode() if time_of else ""})
        return sorted(answers, key=lambda one: one["end"])

    def in_place(self, signed):
        """Returns whether the digits of a signature stood where they are when it was made, as far as that can be told.
        A document can also be signed as any file is, with the digits in a file of their own, and be made so that it
        reads otherwise once they are put into it. The table that its end leads to is then in two places: where it is
        without the digits and where it is with them."""
        _, length, second, rest = signed
        last = min(rest, 1000)
        data = os.pread(self.file, last, second + rest - last)
        # The last one is what a reader goes by, also when it makes no sense.
        leads = LEADS.fullmatch(data, max(0, data.rfind(b"startxref")))
        if not leads or int(leads[1]) < second:
            return False
        there, without = (os.pread(self.file, 1000, place)
                          for place in (int(leads[1]), int(leads[1]) + second - length))
        passed = NOTHING.match(without).end()
        # A thousand bytes of nothing hide what comes after them.
        return bool(TABLE.match(there, NOTHING.match(there).end())) \
            and not TABLE.match(without, passed) and (passed < len(without) or len(without) < 1000)

    def without_digits(self):
        """Returns the file as it is to be read, open: a copy with zeros for the digits of its signatures, if it has
        any. Nobody signs the digits themselves, and a document can be made so that they are a part of its pages."""
        places = [entry["range"][1:3] for entry in self.found if entry["end"]]
        if not places:
            return self.file
        path, size, piece = os.path.join(self.folder, "shown.pdf"), os.fstat(self.file).st_size, 1 << 20
        try:
            # The folder is in memory, and other programs have files there too.
            room = os.statvfs(self.folder)
            if size > room.f_bavail * room.f_frsize // 2:
                raise OSError(errno.ENOSPC, os.strerror(errno.ENOSPC))
            with open(path, "xb") as copy:
                for at in range(0, size, piece):
                    copy.write(os.pread(self.file, piece, at))
                for start, end in places:
                    copy.seek(start + 1)
                    copy.write(b"0" * (end - start - 2))
            return os.open(path, os.O_RDONLY | os.O_CLOEXEC)
        except OSError:
            with contextlib.suppress(FileNotFoundError):
                os.unlink(path)
            # What is shown then is not what was signed for certain.
            for entry in self.found:
                entry["clear"] = False
            return self.file

    def forget(self):
        """Takes away the copy that is shown."""
        if self.shown != self.file:
            os.close(self.shown)
            os.unlink(os.path.join(self.folder, "shown.pdf"))
            self.shown = self.file

    def with_digits(self, new):
        """Puts the digits of the signatures back in a file that is the document as it is shown with more after it."""
        with open(new.name, "r+b") as file:
            for entry in self.found:
                if entry["end"]:
                    _, start, end, _ = entry["range"]
                    file.seek(start)
                    file.write(os.pread(self.file, end - start, start))

    def around(self, signed):
        """Returns what is in the object of a signature besides its digits."""
        _, length, second, rest = signed
        wide = min(length, MOST_AROUND)
        before = re.split(rb"\d\s+obj\b", os.pread(self.file, wide, length - wide))
        after = re.split(rb"\bendobj\b", os.pread(self.file, min(rest, MOST_AROUND), second))
        return before[-1] + after[0]

    def checked(self):
        """Returns what "signatures" of read.py tells of them. openssl gets the parts of the file that they are for, in
        a sandbox where nothing reads the PDF."""
        asked = [entry for entry in self.found if entry["end"] and entry["kind"] in KINDS][-MOST_SIGNATURES:]
        states = []
        if asked:
            sandbox = Sandbox(self.file, "signatures.py", beside={"issuers.pem": ISSUERS},
                              room=min(os.fstat(self.file).st_size + 50_000_000, MOST_MEMORY))
            with contextlib.suppress(Refused):
                told = sandbox.told({"ranges": [entry["range"] for entry in asked]}, MOST_TEXT, PATIENCE)
                told = told.get("signatures")
                if isinstance(told, list) and len(told) == len(asked):
                    states = [signature(entry) for entry in told]
        # None of them is taken for checked when that went wrong.
        states = iter(states or [{"state": "unchecked"}] * len(asked))
        answers = []
        for entry in self.found:
            state = next(states) if any(entry is one for one in asked) else {"state": "unchecked"}
            if state["state"] == "unchanged" and not entry["clear"]:
                state = {"state": "unchecked"}
            answers.append({**state, "later": self.goes_on(entry["end"]), "time": moment(entry["time"])})
        return answers

    def end_of(self, signed):
        """Returns where in the file the parts end that a signature is for, or 0 when they are not what they are to be:
        all from the beginning, but for the digits of the signature itself."""
        first, length, second, rest = signed
        if first != 0 or not 0 < length < second <= length + MOST_DIGITS or second + rest > os.fstat(self.file).st_size:
            return 0
        before = os.pread(self.file, min(length, 32), max(0, length - 32))
        digits = os.pread(self.file, second - length, length)
        fits = os.pread(self.file, 5, 0) == b"%PDF-" and before.rstrip().endswith(b"/Contents") \
            and len(digits) % 2 == 0 and re.fullmatch(rb"<[0-9A-Fa-f]+>", digits)
        return second + rest if fits else 0

    def goes_on(self, end):
        """Returns whether there is more in the file after this place than the end of a line."""
        return os.pread(self.file, 1000, end).strip() != b"" or os.fstat(self.file).st_size > end + 1000
