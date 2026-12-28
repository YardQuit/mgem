# SPDX-License-Identifier: GPL-3.0-or-later
"""Saves files, for the scripts of MGEM's programs. What another program wrote in the meantime is not written
over unasked. A file keeps its permissions, a link stays one, and when a save fails the old content is still
there."""
import errno
import os
import stat
import tempfile

from gi.repository import Gio, GLib


class NotSaved(Exception):
    """A file was not saved. Holds a word for the reason."""


def tag_of(file):
    """Returns what changes when a file does, or "any" where nothing tells."""
    return file.query_info("etag::value", Gio.FileQueryInfoFlags.NONE).get_etag() or "any"


def write_all(fd, data, at=0):
    """Writes all of it, however little is taken at once."""
    while at < len(data):
        at += os.pwrite(fd, data[at:], at)


def write_new(path, data, mode):
    """Makes a file, and takes it away again when it cannot be written whole."""
    fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_EXCL, mode)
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
        fd, name = tempfile.mkstemp(prefix=".mgem-", dir=os.path.dirname(path))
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
            # Asks for the room first, while the old content is still whole.
            os.posix_fallocate(fd, 0, len(data))
        write_all(fd, data)
        os.fsync(fd)
    except OSError:
        write_all(fd, old)
        os.ftruncate(fd, size)
        raise
    os.ftruncate(fd, len(data))
    os.fsync(fd)


def save_here(file, tag, data, mode):
    """Saves on this computer. The old file stays whole until the new one is written."""
    if tag == "new":
        write_new(file.get_path(), data, mode)
        return
    path = os.path.realpath(file.get_path())
    try:
        # A pipe would wait for someone to read it.
        fd = os.open(path, os.O_RDWR | os.O_NONBLOCK)
    except FileNotFoundError:
        if tag != "any":
            raise
        write_new(path, data, mode)
        return
    try:
        facts = os.fstat(fd)
        if not stat.S_ISREG(facts.st_mode):
            raise NotSaved("kind")
        if tag not in ("any", tag_of(file)):
            raise NotSaved("changed")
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
        stream.write_all(bytes(data))
    except GLib.Error:
        # Closed in the usual way, the part that was written would take the place of the old file.
        stop = Gio.Cancellable()
        stop.cancel()
        try:
            stream.close(stop)
        except GLib.Error:
            pass
        raise
    stream.close()


def save(file, tag, data, mode=0o666):
    """Saves bytes as a Gio.File, unless it has changed since tag_of gave out the tag. With "new" it is saved only
    where there is no file yet, and with "any" in any case. A new file on this computer has the permissions in mode
    at most.

    Returns the new tag. Raises NotSaved with "changed", "exists", "missing", "denied", "kind" for what is no
    file, "full" or "failed"."""
    try:
        if file.is_native():
            save_here(file, tag, data, mode)
        else:
            save_there(file, tag, data)
        return tag_of(file)
    except OSError as error:
        words = {errno.EEXIST: "exists", errno.ENOENT: "missing", errno.EACCES: "denied", errno.EPERM: "denied",
                 errno.EROFS: "denied", errno.EISDIR: "kind", errno.ENXIO: "kind", errno.ENOSPC: "full",
                 errno.EDQUOT: "full"}
        raise NotSaved(words.get(error.errno, "failed")) from error
    except GLib.Error as error:
        words = {Gio.IOErrorEnum.WRONG_ETAG: "changed", Gio.IOErrorEnum.EXISTS: "exists",
                 Gio.IOErrorEnum.NOT_FOUND: "missing", Gio.IOErrorEnum.PERMISSION_DENIED: "denied",
                 Gio.IOErrorEnum.READ_ONLY: "denied", Gio.IOErrorEnum.NO_SPACE: "full"}
        known = error.matches(Gio.io_error_quark(), error.code)
        raise NotSaved(words.get(error.code, "failed") if known else "failed") from error
