#!/usr/bin/python3 -I
# SPDX-License-Identifier: GPL-3.0-or-later
"""Reads and saves a text file, for the editor:

    file.py read FILE        prints what is in it, and says when it is not for editing
    file.py save FILE TAG    saves the JSON text from its input, unless FILE has changed since TAG
                             was given out; with "new" only where there is no file yet, and with
                             "any" in any case

FILE is a path or a URI. The answer is a JSON object. "problem" in it is a word for what went wrong,
and "locked" one for why the text can be looked at but not changed: what cannot be written back just as
it was is not to be damaged by saving it. A file keeps its permissions, a link stays one, and when a save
fails the old text is still there."""
import errno
import json
import os
import re
import stat
import sys
import tempfile

from gi.repository import Gio, GLib

# Bytes in a file and letters in a line. With more, each key would take too long.
MOST = 2_000_000
LONGEST = 20_000
# Signs that a text document takes for the end of a line.
TAKEN = re.compile("[\u2029\ufdd0\ufdd1]")
FACTS = "standard::type,access::can-write,etag::value"


def answer(**words):
    json.dump(words, sys.stdout)
    sys.exit(0)


def read(file):
    try:
        facts = file.query_info(FACTS, Gio.FileQueryInfoFlags.NONE)
        if facts.get_file_type() != Gio.FileType.REGULAR:
            answer(uri=file.get_uri(), problem="kind")
        stream = file.read()
        data = b""
        # Some files say that they are empty and are not, so it is not asked how large it is.
        while len(data) <= MOST and (piece := stream.read_bytes(MOST + 1 - len(data)).get_data()):
            data += piece
    except GLib.Error as error:
        known = {Gio.IOErrorEnum.NOT_FOUND: "missing", Gio.IOErrorEnum.PERMISSION_DENIED: "denied"}
        problem = known.get(error.code, "failed") if error.matches(Gio.io_error_quark(), error.code) else "failed"
        answer(uri=file.get_uri(), problem=problem)
    if len(data) > MOST:
        answer(uri=file.get_uri(), problem="large")
    if b"\0" in data:
        answer(uri=file.get_uri(), problem="kind")
    try:
        text = data.decode()
    except UnicodeDecodeError:
        answer(uri=file.get_uri(), problem="encoding")
    ends = text.count("\r\n")
    crlf = ends > 0 and ends == text.count("\n")
    if crlf:
        text = text.replace("\r\n", "\n")
    if max(map(len, text.split("\n"))) > LONGEST:
        answer(uri=file.get_uri(), problem="lines")
    writable = not facts.has_attribute("access::can-write") or facts.get_attribute_boolean("access::can-write")
    locked = "ends" if "\r" in text else "signs" if TAKEN.search(text) else "" if writable else "denied"
    answer(uri=file.get_uri(), text=text, crlf=crlf, tag=facts.get_etag() or "any", locked=locked)


def tag_of(file):
    return file.query_info("etag::value", Gio.FileQueryInfoFlags.NONE).get_etag() or "any"


def write_all(fd, data, at=0):
    while at < len(data):
        at += os.pwrite(fd, data[at:], at)


def write_new(path, data):
    """Makes a file, and takes it away again when it cannot be written whole."""
    fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o666)
    try:
        write_all(fd, data)
        os.fsync(fd)
    except OSError:
        os.unlink(path)
        raise
    finally:
        os.close(fd)


def notes_on(path):
    """Returns the names of what is noted on a file, such as access lists. Many network drives have none."""
    try:
        return [name for name in os.listxattr(path) if name != "security.selinux"]
    except OSError as error:
        if error.errno == errno.ENOTSUP:
            return []
        raise


def write_beside(path, facts, data):
    """Writes a new file and puts it in the place of the old one. Returns whether that can be done here."""
    if facts.st_nlink > 1 or facts.st_uid != os.geteuid() or notes_on(path):
        return False
    try:
        fd, name = tempfile.mkstemp(prefix=".mgem-text-", dir=os.path.dirname(path))
    except OSError as error:
        if error.errno in (errno.EACCES, errno.EPERM, errno.EROFS):
            return False
        raise
    try:
        write_all(fd, data)
        if os.fstat(fd).st_gid != facts.st_gid:
            os.fchown(fd, -1, facts.st_gid)
        os.fchmod(fd, stat.S_IMODE(facts.st_mode))
        os.fsync(fd)
        os.replace(name, path)
        return True
    except OSError as error:
        os.unlink(name)
        # The group cannot be given, or something is mounted on the file.
        if error.errno in (errno.EPERM, errno.EBUSY):
            return False
        raise
    finally:
        os.close(fd)


def write_over(fd, size, data):
    """Writes into the file itself, and puts back what was there when that fails."""
    old = b""
    while len(old) < min(size, len(data)) and (piece := os.pread(fd, len(data) - len(old), len(old))):
        old += piece
    try:
        if len(data) > size:
            # Asks for the room first, while the old text is still whole.
            os.posix_fallocate(fd, 0, len(data))
        write_all(fd, data)
        os.fsync(fd)
    except OSError:
        write_all(fd, old)
        os.ftruncate(fd, size)
        raise
    os.ftruncate(fd, len(data))
    os.fsync(fd)


def save_here(file, tag, data):
    """Saves on this computer. The old text stays whole until the new one is written."""
    if tag == "new":
        write_new(file.get_path(), data)
        return
    path = os.path.realpath(file.get_path())
    try:
        # A pipe would wait for someone to read it.
        fd = os.open(path, os.O_RDWR | os.O_NONBLOCK)
    except FileNotFoundError:
        if tag != "any":
            raise
        write_new(path, data)
        return
    try:
        facts = os.fstat(fd)
        if not stat.S_ISREG(facts.st_mode):
            answer(uri=file.get_uri(), problem="kind")
        if tag not in ("any", tag_of(file)):
            answer(uri=file.get_uri(), problem="changed")
        if not write_beside(path, facts, data):
            write_over(fd, facts.st_size, data)
    finally:
        os.close(fd)


def save_there(file, tag, data):
    """Saves in another place, such as a server, by GIO."""
    if tag == "new":
        stream = file.create(Gio.FileCreateFlags.NONE)
    else:
        if tag != "any":
            tag_of(file)
        stream = file.replace(None if tag == "any" else tag, False, Gio.FileCreateFlags.NONE)
    try:
        stream.write_all(data)
    except GLib.Error:
        # Closed in the usual way, the part that was written would take the place of the old text.
        stop = Gio.Cancellable()
        stop.cancel()
        try:
            stream.close(stop)
        except GLib.Error:
            pass
        raise
    stream.close()


def save(file, tag):
    # Input that was cut off is no JSON, and then nothing is written.
    try:
        given = json.loads(sys.stdin.buffer.read())
        data = (given["text"].replace("\n", "\r\n") if given["crlf"] else given["text"]).encode()
    except (ValueError, KeyError):
        answer(uri=file.get_uri(), problem="failed")
    try:
        (save_here if file.is_native() else save_there)(file, tag, data)
        answer(uri=file.get_uri(), tag=tag_of(file))
    except OSError as error:
        words = {errno.EEXIST: "exists", errno.ENOENT: "missing", errno.EACCES: "denied", errno.EPERM: "denied",
                 errno.EROFS: "denied", errno.EISDIR: "kind", errno.ENXIO: "kind", errno.ENOSPC: "full",
                 errno.EDQUOT: "full"}
        answer(uri=file.get_uri(), problem=words.get(error.errno, "failed"))
    except GLib.Error as error:
        words = {Gio.IOErrorEnum.WRONG_ETAG: "changed", Gio.IOErrorEnum.EXISTS: "exists",
                 Gio.IOErrorEnum.NOT_FOUND: "missing", Gio.IOErrorEnum.PERMISSION_DENIED: "denied",
                 Gio.IOErrorEnum.READ_ONLY: "denied", Gio.IOErrorEnum.NO_SPACE: "full"}
        problem = words.get(error.code, "failed") if error.matches(Gio.io_error_quark(), error.code) else "failed"
        answer(uri=file.get_uri(), problem=problem)


if __name__ == "__main__":
    asked = Gio.File.new_for_commandline_arg(sys.argv[2])
    if sys.argv[1] == "read":
        read(asked)
    else:
        save(asked, sys.argv[3])
