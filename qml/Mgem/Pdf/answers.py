# SPDX-License-Identifier: GPL-3.0-or-later
"""Looks at what comes out of the sandboxes, and at what the window asks for, before read.py goes by it. Each of these
returns the value as it is to be used, or raises Refused when it is not of the form that it is to have."""
import datetime
import re
import unicodedata

from sandbox import Refused

MOST_PAGES = 50_000
# Links or areas on one page.
MOST_AREAS = 20_000
# Letters in a note. The window gives no room for more either.
MOST_NOTE = 100_000
# Letters of a name in a certificate.
MOST_NAME = 60
# Letters that show as nothing, though Unicode has them for letters or signs.
UNSEEN = "\u115f\u1160\u2800\u3164\uffa0"
# The time of a signature, of which only the year has to be there.
TIME = re.compile(r"D:(\d{4})(\d\d)?(\d\d)?(\d\d)?(\d\d)?(\d\d)?(?:Z.*|([+-]\d\d)'?(\d\d)?'?)?", re.ASCII)
# How far a selection goes: by letters, by words or by lines.
STYLES = ("letters", "words", "lines")
# Changes to a document, and choices of a field.
MOST_CHANGES = 100_000
# Points in the lines of a drawing by hand.
MOST_POINTS = 20_000
MOST_CHOICES = 10_000
# The addresses that a link may have, in the letters that the standard allows. Browsers take a backslash
# for a slash, and some mail programs attach a file that a link names.
WEB = re.compile(r"(?=[!-\[\]-~]{1,2000}$)(https?://[^/?#].*"
                 r"|mailto:[^?]+(\?(subject|body|cc|bcc|to)=[^&]*(&(subject|body|cc|bcc|to)=[^&]*)*)?)", re.IGNORECASE)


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
    if not isinstance(entry, dict) or entry.get("kind") not in ("note", "highlight", "underline", "strikeout", "ink"):
        raise Refused("broken")
    words = text(entry.get("text"))
    return {"kind": entry["kind"], "area": area(entry.get("area")), "text": words[:MOST_NOTE],
            "fixed": entry.get("fixed") is not False or len(words) > MOST_NOTE}


def redaction(entry, pages):
    """Returns the place if it is one that can become black, in a document with so many pages."""
    if not isinstance(entry, dict) or not isinstance(entry.get("areas"), list) \
            or not 0 < len(entry["areas"]) <= MOST_AREAS:
        raise Refused("broken")
    return {"page": int(number(entry.get("page"), 0, pages - 1)), "areas": [room(one) for one in entry["areas"]]}


def certified(value):
    """Returns a name from a certificate as one short line. Letters that are not seen or that turn the direction of
    others are left out, and so are marks piled up on one letter."""
    letters, marks = "", 0
    for letter in " ".join(text(value).split()):
        kind = unicodedata.category(letter)
        marks = marks + 1 if kind[0] == "M" else 0
        if kind[0] != "C" and letter not in UNSEEN and marks <= 2:
            letters += letter
    letters = letters.strip()
    return letters if len(letters) <= MOST_NAME else letters[:MOST_NAME] + "..."


def moment(value):
    """Returns a time of a PDF as in ISO 8601, or an empty text when it is none."""
    found = TIME.fullmatch(value)
    if not found:
        return ""
    year, month, day, *clock = (int(part) if part else least for part, least in zip(found.groups(), (1, 1, 1, 0, 0, 0)))
    zone = None
    try:
        if found[7]:
            ahead = datetime.timedelta(hours=int(found[7][1:]), minutes=int(found[8] or 0))
            zone = datetime.timezone(-ahead if found[7][0] == "-" else ahead)
        elif "Z" in value:
            zone = datetime.timezone.utc
        return datetime.datetime(year, month, day, *clock, tzinfo=zone).isoformat()
    except ValueError:
        return ""


def signature(entry):
    """Returns what was found of a signature."""
    if not isinstance(entry, dict) or entry.get("state") not in ("unchanged", "altered", "unchecked"):
        raise Refused("broken")
    if entry["state"] != "unchanged":
        return {"state": entry["state"]}
    signer, issuer = entry.get("signer"), entry.get("issuer")
    if not isinstance(signer, dict) or not isinstance(issuer, dict):
        raise Refused("broken")
    trust = entry.get("trust")
    return {"state": "unchanged", "trust": trust if trust in ("trusted", "expired") else "unknown",
            "signer": {"name": certified(signer.get("CN", "")), "firm": certified(signer.get("O", "")),
                       "mail": certified(signer.get("emailAddress", ""))},
            "issuer": certified(issuer.get("CN") or issuer.get("O") or "")}


def identity(entry):
    """Returns what is known of a certificate to sign with, from what was found of a signature by it."""
    found = signature(entry)
    begins, ends = (day(entry.get(key)) for key in ("begins", "ends"))
    if found["state"] != "unchanged" or not re.fullmatch("[0-9a-f]{64}", text(entry.get("certificate"))):
        raise Refused("broken")
    return {**found, "certificate": entry["certificate"], "begins": begins, "ends": ends,
            "fitting": entry.get("fitting") is True}


def day(value):
    """Returns a time as openssl writes that of a certificate, as in ISO 8601."""
    try:
        return datetime.datetime.fromisoformat(text(value)).astimezone(datetime.timezone.utc).isoformat()
    except (ValueError, OverflowError) as error:
        raise Refused("broken") from error


def appearance(entry, pages):
    """Returns where a signature is to be seen, and with which drawing, in a document with so many pages."""
    if not isinstance(entry, dict):
        raise Refused("broken")
    ink = entry.get("ink")
    if ink is not None:
        if not isinstance(ink, dict):
            raise Refused("broken")
        ink = {"area": room(ink.get("area")), "strokes": drawing(ink.get("strokes")),
               "line": number(ink.get("line"), 0.1, 100)}
    return {"page": int(number(entry.get("page"), 0, pages - 1)), "area": room(entry.get("area")),
            "words": room(entry.get("words")), "ink": ink}


def spot(value):
    """Returns the value if it is a place [x, y]."""
    if not isinstance(value, list) or len(value) != 2:
        raise Refused("broken")
    return [number(side) for side in value]


def room(value):
    """Returns the value if it is an area that something can be put in."""
    found = area(value)
    if found[2] <= 0 or found[3] <= 0:
        raise Refused("broken")
    return found


def drawing(value):
    """Returns the value if it is a drawing by hand: its lines, each as places [x, y] from 0 to 1."""
    if not isinstance(value, list) or not value or not all(isinstance(line, list) and len(line) > 1 for line in value) \
            or sum(map(len, value)) > MOST_POINTS:
        raise Refused("broken")
    return [[[number(side, 0, 1) for side in spot(place)] for place in line] for line in value]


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
    if kind == "ink":
        return {"mark": kind, "page": page(entry), "area": room(entry.get("area")),
                "strokes": drawing(entry.get("strokes")), "line": number(entry.get("line"), 0.1, 100)}
    if kind in ("redact", "spare"):
        places = entry.get("places")
        if not isinstance(places, list) or not 0 < len(places) <= MOST_CHANGES:
            raise Refused("broken")
        return {"mark": kind, "places": [redaction(place, pages) for place in places]}
    if kind not in ("text", "remove"):
        raise Refused("broken")
    found = {"mark": kind, "page": page(entry), "place": int(number(entry.get("place"), 0, MOST_AREAS))}
    return {**found, "text": text(entry.get("text"))} if kind == "text" else found


def alike(some, others):
    """Returns whether two lists of marks are the same, but for how exactly a file has their places."""
    return len(some) == len(others) and all(
        {**one, "area": 0} == {**other, "area": 0} and all(abs(a - b) < 0.1 for a, b in zip(one["area"], other["area"]))
        for one, other in zip(some, others))
