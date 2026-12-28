# SPDX-License-Identifier: GPL-3.0-or-later
"""Makes copies of open files that nobody else writes to, in folders of our own on the disk."""
import contextlib
import errno
import fcntl
import glob
import os
import shutil
import stat
import subprocess
import tempfile
import time

NAMED = "mgem-pdf-"
# Where the folders are. A file in the home folder can often be cloned only within that.
USUAL = "/var/tmp"
PLACES = (USUAL, os.environ.get("XDG_CACHE_HOME") or os.path.expanduser("~/.cache"))


def copied(file, new, start, size):
    """Writes a part of an open file to the end of a new one."""
    while size > 0:
        data = os.pread(file, min(size, 1 << 20), start)
        if not data:
            raise OSError(errno.EIO, os.strerror(errno.EIO))
        new.write(data)
        start, size = start + len(data), size - len(data)


def cloned(file, path):
    """Writes a clone of an open file, which takes no time and no room, and returns whether the file system can do
    that. What is written to either of them later is not in the other."""
    with open(path, "xb") as new:
        with contextlib.suppress(OSError):
            fcntl.ioctl(new, fcntl.FICLONE, file)
            return True
    os.unlink(path)
    return False


def doubled(file, path):
    """Writes a copy of an open file, a clone if possible. When it would take more than half of the room that is left,
    it is an OSError, and there is no copy."""
    if cloned(file, path):
        return
    size, room = os.fstat(file).st_size, os.statvfs(os.path.dirname(path))
    if size > room.f_bavail * room.f_frsize // 2:
        raise OSError(errno.ENOSPC, os.strerror(errno.ENOSPC))
    try:
        with open(path, "xb") as new:
            copied(file, new, 0, size)
    except OSError:
        os.unlink(path)
        raise


class Own:
    """A folder with a copy of an open file, which is open as "file" and cannot be written to by it. The folder is there
    until it is ended, or the program is, even by a signal that cannot be caught."""

    def __init__(self, file):
        # Another file system can be the one where a clone is possible.
        for place in [one for one in PLACES if os.access(one, os.W_OK | os.X_OK)]:
            self.begin(place)
            if cloned(file, self.path):
                break
            self.clear_away()
        else:
            self.begin(USUAL)
            try:
                doubled(file, self.path)
            except BaseException:
                self.clear_away()
                raise
        self.file = os.open(self.path, os.O_RDONLY | os.O_CLOEXEC)
        # Its input comes to an end when this program does. At the end of a session it can be told to stop before that.
        self.guard = subprocess.Popen(["/usr/bin/sh", "-c", 'trap "" TERM INT HUP; read -r _; rm -rf -- "$1"', "sh",
                                       self.folder],
                                      stdin=subprocess.PIPE, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                                      start_new_session=True)

    def begin(self, place):
        """Makes a folder that only we can look into."""
        self.folder = tempfile.mkdtemp(prefix=NAMED, dir=place)
        self.path = os.path.join(self.folder, "own.pdf")
        # Held as long as the folder is in use, so that clear() leaves it alone however old it is.
        self.held = os.open(self.folder, os.O_RDONLY | os.O_CLOEXEC)
        fcntl.flock(self.held, fcntl.LOCK_SH)

    def clear_away(self):
        """Removes the folder."""
        shutil.rmtree(self.folder, ignore_errors=True)
        os.close(self.held)

    def end(self):
        """Ends the copy."""
        os.close(self.file)
        self.guard.stdin.close()
        self.guard.wait()
        # Something can have ended the other one before it was done.
        self.clear_away()


def clear():
    """Removes the folders that a save of ours or a computer that went down left behind."""
    for folder in [one for place in PLACES for one in glob.glob(os.path.join(glob.escape(place), NAMED + "*"))]:
        with contextlib.suppress(OSError):
            facts = os.lstat(folder)
            # A save that is still at work is not that old, and does not hold its folder.
            if not stat.S_ISDIR(facts.st_mode) or facts.st_uid != os.getuid() \
                    or facts.st_mtime > time.time() - 3600:
                continue
            held = os.open(folder, os.O_RDONLY | os.O_CLOEXEC | os.O_NOFOLLOW)
            try:
                fcntl.flock(held, fcntl.LOCK_EX | fcntl.LOCK_NB)
                shutil.rmtree(folder, ignore_errors=True)
            finally:
                os.close(held)
