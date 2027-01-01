# SPDX-License-Identifier: GPL-3.0-or-later
"""Says what is at some addresses, for FileFacts. It reads them from standard input, one on a line, and writes a list
as JSON with an object for each, as FileFacts describes it."""
import json
import os
import sys
from urllib.parse import quote, unquote_to_bytes


def found(path):
    """Return in one word what is at a path."""
    above = os.path.dirname(path)
    if os.path.isdir(path):
        return "folder"
    if os.path.exists(path) and not os.path.isfile(path):
        return "other"
    if os.path.islink(path):
        return "link"
    if os.path.exists(path):
        return "file"
    if not os.path.isdir(above):
        return "nowhere"
    return "free" if os.access(above, os.W_OK) else "closed"


def moved(path, old, new):
    """Return where a path is when what is in the folder old is in new."""
    return new + path[len(old):] if (path + b"/").startswith(old + b"/") else path


def address(path):
    """Return a path as an address. The same letters stay as they are as in Listing.uriOf."""
    return "file://" + quote(path, safe="/!'()*$&+,:=@")


def facts(uri):
    """Return what FileFacts says of an address."""
    path = unquote_to_bytes(uri.removeprefix("file://"))
    if not uri.startswith("file:///") or b"\0" in path:
        return {"found": "nowhere", "link": False, "away": False, "real": "", "place": ""}
    real = os.path.realpath(path)
    # On some systems all that is at home is reached by a link, such as /home, and nobody has to be told.
    home = os.path.normpath(os.path.expanduser(b"~"))
    above = os.path.realpath(home)
    return {"found": found(path), "link": os.path.islink(path),
            "away": moved(os.path.normpath(path), home, above) != real,
            "real": address(real), "place": address(moved(real, above, home))}


if __name__ == "__main__":
    json.dump([facts(line) for line in sys.stdin.read().splitlines()], sys.stdout)
