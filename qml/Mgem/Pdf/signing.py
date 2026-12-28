# SPDX-License-Identifier: GPL-3.0-or-later
"""Signs a PDF with the certificate and key of a .p12 file. Four places have a part in it, and none is trusted by the
others. append.py reads the PDF in a sandbox and writes what is added to its end, with nothing of the key. look.py draws
what is seen of the signature, without either. signer.py has the key and its password, and gets the bytes to sign
without a PDF around them. proof.py looks at what was added. What is here puts them together, has the pages compared
with those that were shown, and looks at what came out in the same way as at the signature of anyone."""
import datetime
import os
import re
import stat
import time

from answers import appearance, identity, text
from sandbox import HERE, MOST_MEMORY, MOST_TEXT, PATIENCE, Refused, Sandbox
from signed import ISSUERS, MOST_DIGITS, SignedFile

# Bytes of a file with a certificate.
MOST_IDENTITY = 10_000_000
# Digits to spare, as not every signature by a key is as long as the last one.
SPARE = 200
# What stands for the digits while the pages are compared, so that any of them would be seen on a page.
LETTERS = b"0123456789abcdefABCDEF"
# How much of the work is done when the pages have been compared.
COMPARED = 0.99
KINDS = ("print", "mark", "layer", "script", "action", "file", "other", "form", "look")


def look_at(path, password, content=None):
    """Returns what is known of the certificate in a .p12 file, and its signature for what is in the file "content", or
    for nothing, in hexadecimal digits. One that is not to be signed with is refused."""
    if not isinstance(password, str) or text(password) != password or "\n" in password or "\0" in password \
            or len(password.encode()) > 1000:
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
        answer = sandbox.told({"password": password}, MOST_TEXT, PATIENCE)
    finally:
        os.close(file)
    if "problem" in answer:
        known = ("wrong", "nokey", "unread", "unusable")
        raise Refused(answer["problem"] if answer["problem"] in known else "broken")
    found, digits = identity(answer), text(answer.get("signature"))
    if not re.fullmatch(r"(?:[0-9a-f]{2})+", digits) or len(digits) > MOST_DIGITS - SPARE:
        raise Refused("broken")
    now = datetime.datetime.now(datetime.timezone.utc)
    if now > datetime.datetime.fromisoformat(found["ends"]):
        raise Refused("expired")
    if now < datetime.datetime.fromisoformat(found["begins"]):
        raise Refused("early")
    if not found["fitting"]:
        raise Refused("unfit")
    return found, digits


def lines(found, now):
    """Returns the lines of text of a signature that is seen, by a certificate as look_at() tells it and at a time."""
    zone = time.strftime("%z", now)
    name = found["signer"]["name"] or found["signer"]["mail"] or found["signer"]["firm"]
    return [line for line in (name, f"{time.strftime('%Y-%m-%d %H:%M', now)} {zone[:3]}:{zone[3:]}") if line]


def reading(file, script, **beside):
    """Returns a sandbox for a script that reads a PDF by qpdf, with room for its objects as JSON."""
    scripts = {name: os.path.join(HERE, name) for name in ("rewrite.py", "append.py") if name != script}
    return Sandbox(file, script, room=min(10 * os.fstat(file).st_size + 200_000_000, MOST_MEMORY),
                   beside={**scripts, **beside})


def signable(signed, password, marks=False):
    """Refuses a PDF, as a SignedFile, that no signature can be added to, or none with notes and marks that are new.
    Returns what it holds that is not shown here, as rewrite.py tells it."""
    if os.pread(signed.file, 5, 0) != b"%PDF-":
        raise Refused("damaged")
    # What only looks like a signature could be there to hide something, and one more could not be checked beside it.
    if not all(entry["end"] for entry in signed.found):
        raise Refused("unclear")
    ends = [entry["end"] for entry in signed.found]
    answer = reading(signed.file, "append.py").told({"password": password, "ends": ends}, MOST_TEXT)
    if answer.get("problem") is not None:
        known = ("locked", "forbidden", "damaged")
        raise Refused(answer["problem"] if answer["problem"] in known else "broken")
    if marks and answer.get("noteless") is not False:
        raise Refused("noteless")
    unseen = answer.get("unseen")
    if not isinstance(unseen, dict) or not all(
            kind in KINDS and isinstance(pages, list) and all(type(page) is int and page >= 0 for page in pages)
            for kind, pages in unseen.items()):
        raise Refused("broken")
    return unseen


def added(old, password, empty, page, look):
    """Returns the part that is added to an open PDF for a signature that is not made yet, on a page. The look is None,
    or an area of the page with the text of its object for each way that a page can be turned. With it come the places
    in the part where the signature and its look begin, and by how much the page is turned."""
    area, looks = look or (None, [])
    request = {"password": password, "signature": empty.decode(), "page": page, "area": area, "looks": looks}
    most = MOST_TEXT + 2 * len(empty) + 2 * max(map(len, looks), default=0)
    part = b"".join(reading(old, "append.py").pour(request, most))
    places = [part.find(one.encode()) for one in looks]
    # The signature is there as it was given, once, and there is no other for the digits to be taken for.
    if part.count(empty) != 1 or part.count(b"/ByteRange") != 1 or not part.endswith(b"\n%%EOF\n") \
            or looks and sum(place >= 0 for place in places) != 1:
        raise Refused("broken")
    turn = next((at for at, place in enumerate(places) if place >= 0), None)
    return part, part.index(empty), None if turn is None else places[turn], None if turn is None else 90 * turn


def drawn(seen, text_lines):
    """Returns the area of a signature that is seen, and the text of the object that draws it, for a page that is turned
    by each number of degrees. It is drawn in a sandbox that has nothing of the PDF."""
    sandbox = Sandbox(None, "look.py", beside={"rewrite.py": os.path.join(HERE, "rewrite.py")})
    request = {**{key: seen[key] for key in ("area", "words", "ink")}, "lines": text_lines}
    content = b"".join(sandbox.pour(request, MOST_TEXT, PATIENCE))
    # Lines and areas, and nothing that could reach for anything else.
    if not re.fullmatch(rb"[-0-9. mlchfwJjS]*", content):
        raise Refused("broken")
    wide, high = seen["area"][2:]
    # It stands upright when the page is seen. Its place and size come from the area of the field.
    return seen["area"], [
        f"<< /Type /XObject /Subtype /Form /BBox [0 0 {wide:.4f} {high:.4f}] /Matrix [{upright} 0 0] /Resources << >> "
        f"/Length {len(content)} >>\nstream\n{content.decode()}\nendstream"
        for upright in ("1 0 0 1", "0 1 -1 0", "-1 0 0 -1", "0 -1 1 0")]


def copied(file, new, start, size):
    """Writes a part of an open file to the end of a new one."""
    while size > 0:
        data = os.pread(file, min(size, 1 << 20), start)
        if not data:
            raise Refused("broken")
        new.write(data)
        start, size = start + len(data), size - len(data)


def sign(old, folder, password, wish, pages, same, step):
    """Returns an open PDF, whose pages have these sizes, with a signature after it, as an open file in the folder. The
    wish is that of "save" in read.py. The new file is shown to a function before it is signed, with where the signature
    is seen, which refuses it when its pages are not the same as those that were shown. Between the parts of the work
    before that, another function is called with 0 for how much is done, and can give it up by what it raises."""
    before, seen = SignedFile(old), wish.get("seen")
    seen = None if seen is None else appearance(seen, len(pages))
    signable(before, password)
    step(0)
    known, trial = look_at(wish["path"], wish["password"])
    if known["certificate"] != wish["certificate"]:
        raise Refused("swapped")
    now, wide = time.localtime(), len(trial) + SPARE
    zone = time.strftime("%z", now)
    head = (f"<< /Type /Sig /Filter /Adobe.PPKLite /SubFilter /adbe.pkcs7.detached "
            f"/M (D:{time.strftime('%Y%m%d%H%M%S', now)}{zone[:3]}'{zone[3:]}') /ByteRange ").encode()
    empty = head + b"[" + b" ".join([b"0" * 10] * 4) + b"] /Contents <" + b"0" * wide + b"> >>"
    look = seen and drawn(seen, lines(known, now))
    part, signature, look_at_place, turn = added(old, password, empty, seen["page"] if seen else 0, look)
    step(0)

    path, content, size = os.path.join(folder, "signed.pdf"), os.path.join(folder, "content"), os.fstat(old).st_size
    begins = size + signature + empty.index(b"<0")
    ends, whole = begins + wide + 2, size + len(part)
    span = [0, begins, ends, whole - ends]
    with open(path, "xb") as new:
        # What was there is taken from the document itself, and not from the sandbox.
        copied(old, new, 0, size)
        new.write(part)
        new.seek(size + signature + len(head))
        new.write(b"[%010d %010d %010d %010d]" % tuple(span))
        new.seek(begins + 1)
        new.write((LETTERS * (wide // len(LETTERS) + 1))[:wide])
    with open(path, "rb") as new:
        facts = {"size": size, "page": seen["page"] if seen else 0, "signature": size + signature, "range": span,
                 "look": size + look_at_place if seen else None, "area": seen and seen["area"], "turn": turn}
        proof = reading(new.fileno(), "proof.py", **{"old.pdf": os.path.realpath(f"/proc/self/fd/{old}")})
        if proof.told({"password": password, "added": facts}, MOST_TEXT).get("holds") is not True:
            raise Refused("unsigned")
        step(0)
        same(new.fileno(), seen)
        with open(content, "xb") as signed:
            copied(new.fileno(), signed, 0, begins)
            copied(new.fileno(), signed, ends, whole - ends)
    made, digits = look_at(wish["path"], wish["password"], content)
    os.unlink(content)
    if made["certificate"] != known["certificate"]:
        raise Refused("swapped")
    if len(digits) > wide:
        raise Refused("unsigned")
    with open(path, "r+b") as new:
        new.seek(begins + 1)
        new.write(digits.encode().ljust(wide, b"0"))
    new = open(path, "rb")
    try:
        check(before, SignedFile(new.fileno()), known)
    except BaseException:
        new.close()
        raise
    return new


def check(before, after, known):
    """Refuses a signed document unless its last signature holds and is by the known certificate, and those before are
    as they were."""
    def told(one):
        """Returns what is not to be different."""
        return {key: value for key, value in one.items() if key != "later"}

    earlier, found = before.checked(), after.checked()
    if len(found) != len(earlier) + 1 or list(map(told, found[:-1])) != list(map(told, earlier)):
        raise Refused("unsigned")
    last = found[-1]
    if last["state"] != "unchanged" or last["later"] \
            or any(last[key] != known[key] for key in ("trust", "signer", "issuer")):
        raise Refused("unsigned")
