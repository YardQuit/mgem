#!/usr/bin/python3 -I
# SPDX-License-Identifier: GPL-3.0-or-later
"""Writes one PDF with its pages in another order, by qpdf. read.py runs this in a sandbox, and nothing
else should.

    rewrite.py PATH

The input is one line of JSON: the "password" or null, and "pages" as a list of [page, turn], with the
number of the page in the file from 0 and the degrees that it is turned to the right. The output is the new
PDF, with the same password. Without "pages" it is only told whether the document is signed:
{"signed": true}. When it fails, the exit status is not 0."""
import json
import os
import re
import resource
import subprocess
import sys

# What qpdf is asked for goes through files, as there can be more of it than fits on a command line.
WORDS, SECRET, CHANGES = "/tmp/words", "/tmp/secret", "/tmp/changes"
# What a JSON file that changes a PDF begins with. qpdf wants all of it, and uses only the first two.
HEAD = {"jsonversion": 2, "pdfversion": "1.7", "pushedinheritedpageresources": False, "calledgetallpages": False,
        "maxobjectid": 1}


def qpdf(*words, **options):
    """Runs qpdf with a word to a line of a file, and returns its output."""
    with open(WORDS, "w", encoding="utf-8") as file:
        file.write("".join(word + "\n" for word in words))
    done = subprocess.run(["/usr/bin/qpdf", "@" + WORDS], stdin=subprocess.DEVNULL, check=False, **options)
    # With 3 there was something to mend, and it was.
    if done.returncode not in (0, 3):
        sys.exit(1)
    return done.stdout


def facts(source, *words):
    """Returns what qpdf tells about the document as JSON."""
    return json.loads(qpdf(*source, "--json=2", *words, stdout=subprocess.PIPE))


def signed(source):
    """Returns whether someone has signed the document. A place for a signature alone is none."""
    fields = facts(source, "--json-key=acroform")["acroform"]["fields"]
    return any(field["fieldtype"] == "/Sig" and field["value"] for field in fields)


def leaves(entry, kept):
    """Returns whether a bookmark leads to a page that is taken out."""
    page = entry["destpageposfrom1"]
    return page is not None and page - 1 not in kept


def thinned(entries, kept):
    """Returns the bookmarks without those of pages that are taken out. One stays while it has others below it."""
    found = []
    for entry in entries:
        below = thinned(entry["kids"], kept)
        if below or not leaves(entry, kept):
            found.append({**entry, "kids": below})
    return found


def seen(entries):
    """Returns how many bookmarks are seen while those that are shut stay so."""
    return sum(1 + (seen(entry["kids"]) if entry["open"] else 0) for entry in entries)


def tie(values, name, entries, kept):
    """Notes in the values of the objects how the bookmarks below the object of that name hang together."""
    for key in ("/First", "/Last"):
        values[name].pop(key, None)
    if entries:
        values[name].update({"/First": entries[0]["object"], "/Last": entries[-1]["object"]})
    for at, entry in enumerate(entries):
        value = values[entry["object"]]
        for key in ("/Prev", "/Next", "/Count"):
            value.pop(key, None)
        if at > 0:
            value["/Prev"] = entries[at - 1]["object"]
        if at + 1 < len(entries):
            value["/Next"] = entries[at + 1]["object"]
        if entry["kids"]:
            value["/Count"] = seen(entry["kids"]) * (1 if entry["open"] else -1)
        if leaves(entry, kept):
            value.pop("/Dest", None)
            value.pop("/A", None)
        tie(values, entry["object"], entry["kids"], kept)


def flat(entries):
    """Returns all bookmarks in one list."""
    return [one for entry in entries for one in [entry, *flat(entry["kids"])]]


def bookmarks(source, kept):
    """Returns the options that take out the bookmarks of the pages that are not kept."""
    before = facts(source, "--json-key=outlines")["outlines"]
    if not any(leaves(entry, kept) for entry in flat(before)):
        return []

    def objects(wanted):
        # In a damaged document it can be any text, also one with a line that qpdf would take for an option.
        if not all(isinstance(name, str) and re.fullmatch(r"trailer|\d+ \d+ R", name) for name in wanted):
            sys.exit(1)
        asked = ("--json-object=" + name.removesuffix(" R").replace(" ", ",") for name in wanted)
        found = facts(source, "--json-key=qpdf", *asked)["qpdf"][1]
        return {name.removeprefix("obj:"): entry["value"] for name, entry in found.items()}

    catalog = objects(["trailer"])["trailer"]["/Root"]
    root = objects([catalog])[catalog]["/Outlines"]
    after = thinned(before, kept)
    values = objects([root, *(entry["object"] for entry in flat(after))])
    tie(values, root, after, kept)
    values[root]["/Count"] = seen(after)
    with open(CHANGES, "w", encoding="utf-8") as file:
        json.dump({"version": 2, "qpdf": [HEAD, {f"obj:{name}": {"value": value} for name, value in values.items()}]},
                  file)
    return ["--update-from-json=" + CHANGES]


def main(path):
    """Does what the input asks for."""
    # As in inside.py, with some room for the files with words.
    resource.setrlimit(resource.RLIMIT_NPROC, (8, 8))
    resource.setrlimit(resource.RLIMIT_FSIZE, (50_000_000, 50_000_000))
    request = json.loads(sys.stdin.buffer.readline())
    source = [path]
    if request["password"] is not None:
        with open(SECRET, "w", encoding="utf-8") as file:
            file.write(request["password"])
        source.append("--password-file=" + SECRET)
    if "pages" not in request:
        print(json.dumps({"signed": signed(source)}))
        return
    pages = request["pages"]
    turns = {turn: ",".join(str(at) for at, (_, own) in enumerate(pages, 1) if own == turn) for turn in (90, 180, 270)}
    qpdf(*source, *bookmarks(source, {page for page, _ in pages}),
         # Otherwise a drawing that a page only names would keep what was on another.
         "--remove-unreferenced-resources=yes", "--pages", ".", ",".join(str(page + 1) for page, _ in pages), "--",
         *(f"--rotate=+{turn}:{places}" for turn, places in turns.items() if places), "-")


if __name__ == "__main__":
    main(sys.argv[1])
