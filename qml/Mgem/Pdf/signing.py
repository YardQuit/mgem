# SPDX-License-Identifier: GPL-3.0-or-later
"""Signs a PDF with the certificate and key of a .p12 file. Three places have a part in it, and none is trusted by the
others. append.py reads the PDF in a sandbox and writes what is added to its end, with nothing of the key. signer.py has
the key and its password in another one, and gets the bytes to sign without a PDF around them. What is here puts them
together, and looks at what came out in the same way as at the signature of anyone."""
import contextlib
import datetime
import os
import stat
import time

from answers import appearance, identity, sizes, text
from sandbox import MOST_MEMORY, MOST_TEXT, Refused, Sandbox
from signed import ISSUERS, MOST_DIGITS, SignedFile

HERE = os.path.dirname(os.path.abspath(__file__))
# Bytes of a file with a certificate.
MOST_IDENTITY = 10_000_000
# Digits to spare, as not every signature by a key is as long as the last one.
SPARE = 200
# What the numbers of a signature's range are at first, and how it is written.
EMPTY = b"/ByteRange [" + b" ".join([b"0" * 10] * 4) + b"]"
# Points of the longer side of a page when it is compared.
COMPARED = 700


def look_at(path, password, content=None):
    """Returns what is known of the certificate in a .p12 file, and its signature for what is in the file "content", or
    for nothing, in hexadecimal digits. One that is not to be signed with is refused."""
    if not isinstance(password, str) or "\n" in password or "\0" in password or len(password.encode()) > 1000:
        raise Refused("wrong")
    beside = {"signatures.py": os.path.join(HERE, "signatures.py"), "issuers.pem": ISSUERS}
    try:
        # Not waiting for a pipe that nobody writes to.
        file = os.open(path, os.O_RDONLY | os.O_CLOEXEC | os.O_NONBLOCK)
    except (OSError, ValueError) as error:
        raise Refused("unread") from error
    try:
        facts = os.fstat(file)
        if not stat.S_ISREG(facts.st_mode) or facts.st_size > MOST_IDENTITY:
            raise Refused("unread")
        sandbox = Sandbox(file, "signer.py", beside={**beside, "content": content} if content else beside)
        answer = sandbox.told({"password": password}, MOST_TEXT)
    finally:
        os.close(file)
    if "problem" in answer:
        known = ("wrong", "nokey", "unread", "unsigned")
        raise Refused(answer["problem"] if answer["problem"] in known else "broken")
    found, digits = identity(answer), text(answer.get("signature"))
    try:
        if not 0 < len(bytes.fromhex(digits)) * 2 == len(digits) < MOST_DIGITS - SPARE:
            raise Refused("broken")
    except ValueError as error:
        raise Refused("broken") from error
    now = datetime.datetime.now(datetime.timezone.utc)
    if now > datetime.datetime.fromisoformat(found["ends"]):
        raise Refused("expired")
    if now < datetime.datetime.fromisoformat(found["begins"]):
        raise Refused("early")
    if not found["fitting"]:
        raise Refused("unfit")
    return found, digits


def appender(file):
    """Returns a sandbox for append.py, with room for the objects of the file as JSON."""
    return Sandbox(file, "append.py", room=min(10 * os.fstat(file).st_size + 200_000_000, MOST_MEMORY),
                   beside={"rewrite.py": os.path.join(HERE, "rewrite.py")})


def refuse_unsignable(file, password):
    """Refuses an open PDF that no signature can be added to."""
    answer = appender(file).told({"password": password}, MOST_TEXT)
    if answer.get("problem") is not None:
        raise Refused(answer["problem"] if answer["problem"] in ("locked", "forbidden") else "broken")


def copied(file, new, start, size):
    """Writes a part of an open file to the end of a new one."""
    while size > 0:
        data = os.pread(file, min(size, 1 << 20), start)
        if not data:
            raise Refused("broken")
        new.write(data)
        start, size = start + len(data), size - len(data)


def sign(old, folder, password, wish, pages):
    """Returns the open PDF, whose pages have these sizes, with a signature after it, as an open file in the folder. The
    wish is that of "save" in read.py."""
    seen = wish.get("seen")
    seen = None if seen is None else appearance(seen, len(pages))
    refuse_unsignable(old, password)
    known, trial = look_at(wish["path"], wish["password"])
    if known["certificate"] != wish["certificate"]:
        raise Refused("swapped")
    now, wide = time.localtime(), len(trial) + SPARE
    zone = time.strftime("%z", now)
    empty = (f"<< /Type /Sig /Filter /Adobe.PPKLite /SubFilter /adbe.pkcs7.detached "
             f"/M (D:{time.strftime('%Y%m%d%H%M%S', now)}{zone[:3]}'{zone[3:]}') ").encode() \
        + EMPTY + b" /Contents <" + b"0" * wide + b"> >>"
    lines = [known["signer"]["name"] or known["signer"]["mail"] or known["signer"]["firm"],
             f"{time.strftime('%Y-%m-%d %H:%M', now)} {zone[:3]}:{zone[3:]}"]
    request = {"password": password, "signature": empty.decode(), "lines": list(filter(None, lines)),
               **(seen or {"page": 0, "area": None})}
    added = b"".join(appender(old).pour(request, MOST_TEXT + 2 * len(empty)))
    # The signature is there as it was given, once, and there is no other for the digits to be taken for.
    if added.count(empty) != 1 or added.count(b"/ByteRange") != 1 or not added.endswith(b"\n%%EOF\n"):
        raise Refused("broken")

    path, content, size = os.path.join(folder, "signed.pdf"), os.path.join(folder, "content"), os.fstat(old).st_size
    begins = size + added.index(empty) + empty.index(b"<0")
    ends = begins + wide + 2
    whole = size + len(added)
    range_at = begins - len(b" /Contents ") - len(EMPTY)
    with open(path, "xb") as new:
        # What was there is taken from the document itself, and not from the sandbox.
        copied(old, new, 0, size)
        new.write(added)
        new.seek(range_at)
        new.write(b"/ByteRange [%010d %010d %010d %010d]" % (0, begins, ends, whole - ends))
    with open(path, "rb") as new, open(content, "xb") as part:
        copied(new.fileno(), part, 0, begins)
        copied(new.fileno(), part, ends, whole - ends)
    made, digits = look_at(wish["path"], wish["password"], content)
    os.unlink(content)
    if made["certificate"] != known["certificate"]:
        raise Refused("swapped")
    if len(digits) > wide:
        raise Refused("unsigned")
    with open(path, "r+b") as new:
        new.seek(begins + 1)
        new.write(digits.encode())
    new = open(path, "rb")
    try:
        check(old, new.fileno(), folder, known, pages, seen)
    except BaseException:
        new.close()
        raise
    return new


def check(old, new, folder, known, pages, seen):
    """Refuses a signed document unless it begins with the old one, its last signature holds and is by the known
    certificate, those before are as they were, and its pages look the same but for where that one is seen."""
    size, piece = os.fstat(old).st_size, 1 << 20
    if any(os.pread(old, min(piece, size - at), at) != os.pread(new, min(piece, size - at), at)
           for at in range(0, size, piece)):
        raise Refused("unsigned")
    with contextlib.ExitStack() as stack:
        documents = []
        for name, file in (("before", old), ("after", new)):
            os.mkdir(os.path.join(folder, name))
            documents.append(SignedFile(file, os.path.join(folder, name)))
            stack.callback(documents[-1].forget)
        before, after = documents

        def told(one):
            return {key: value for key, value in one.items() if key != "later"}

        earlier, found = before.checked(), after.checked()
        if len(found) != len(earlier) + 1 or list(map(told, found[:-1])) != list(map(told, earlier)):
            raise Refused("unsigned")
        last = found[-1]
        if last["state"] != "unchanged" or last["later"] \
                or any(last[key] != known[key] for key in ("trust", "signer", "issuer")):
            raise Refused("unsigned")
        compare(before.shown, after.shown, pages, seen)


def compare(old, new, pages, seen):
    """Refuses two documents whose pages do not look the same, but for the area of a signature that is seen. What is
    added to a document could change it otherwise, and would be signed with it."""
    sandboxes = [Sandbox(old), Sandbox(new)]
    try:
        found = [sizes(sandbox.ask({"do": "open", "password": None})[0]) for sandbox in sandboxes]
        if found[0] != found[1] or len(found[0]) != len(pages):
            raise Refused("unsigned")
        for page, size in enumerate(found[0]):
            scale = COMPARED / max(size)
            wide, high = (max(1, round(side * scale)) for side in size)
            asked = {"do": "draw", "page": page, "width": wide, "height": high}
            pictures = [bytearray(sandbox.ask(asked, wide * high * 4)[1]) for sandbox in sandboxes]
            if seen and seen["page"] == page:
                left, top, across, down = (side * scale for side in seen["area"])
                start, end = max(0, int(left) - 2), min(wide, int(left + across) + 3)
                for row in range(max(0, int(top) - 2), min(high, int(top + down) + 3)):
                    for picture in pictures:
                        picture[(row * wide + start) * 4:(row * wide + end) * 4] = bytes(max(0, end - start) * 4)
            if pictures[0] != pictures[1] or len(pictures[0]) != wide * high * 4:
                raise Refused("unsigned")
    finally:
        for sandbox in sandboxes:
            sandbox.end()
