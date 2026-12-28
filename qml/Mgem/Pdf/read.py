#!/usr/bin/python3 -I
# SPDX-License-Identifier: GPL-3.0-or-later
"""Reads a PDF for a program to show:

    read.py PATH FOLDER

poppler reads the file in a sandbox (inside.py) that has no network and sees no files but the
system's own. What comes out of it is not trusted: only pictures as plain points, numbers and text
are taken, and looked at here before they are passed on.

Each line of the input is a request as JSON, and each has one answer:

    {"do": "open", "password": "..."}   {"pages": [[width, height], ...], "title": "..."}
    {"do": "draw", "page": 0, "width": 800, "height": 1100}   {"picture": 7, "file": "..."}
        in a new folder in FOLDER
    {"do": "drop", "picture": 7}   {}
    {"do": "links", "page": 0}   {"links": [{"area": [x, y, width, height], ...}]}
        with "page" and "top" where it leads to a place in the document, "uri" for an address of the
        web or for mail, and "refused" for everything else, which is not followed
    {"do": "select", "page": 0, "start": [x, y], "end": [x, y], "style": "letters"}
        {"text": "...", "areas": [...]}, by "letters", "words" or "lines"
    {"do": "find", "page": 0, "text": "..."}   {"areas": [...]}

Places are in points from the upper left corner of the page. An answer with a "problem" says what
went wrong: "password" for a missing or wrong one, "broken", "slow", "missing" for a file that
cannot be read, or "sandbox" when there is none. There is no reading without the sandbox."""
import ctypes
import errno
import json
import os
import re
import resource
import select
import shutil
import signal
import stat
import struct
import subprocess
import sys
import tempfile
import time

# Seconds for one answer, after which the sandbox is ended and begun again.
PATIENCE = 20
# Bytes for the sandbox, and for one line of an answer.
MOST_MEMORY = 4_000_000_000
MOST_TEXT = 8_000_000
# Points in a picture, 4 bytes each.
MOST_SHOWN = 40_000_000
MOST_PAGES = 50_000
# Links or areas on one page.
MOST_AREAS = 20_000
# The addresses that a link may have, in the letters that the standard allows. Browsers take a backslash
# for a slash, and some mail programs attach a file that a link names.
WEB = re.compile(r"(?=[!-\[\]-~]{1,2000}$)(https?://[^/?#].*"
                 r"|mailto:[^?]+(\?(subject|body|cc|bcc|to)=[^&]*(&(subject|body|cc|bcc|to)=[^&]*)*)?)", re.IGNORECASE)
# What the sandbox may not ask of the kernel: to look into other processes, to use its store of keys, and
# to reach anything through sockets, which do not all belong to the network.
FORBIDDEN = """ptrace process_vm_readv process_vm_writev process_madvise pidfd_getfd pidfd_open kcmp keyctl add_key
    request_key socket socketpair io_uring_setup io_uring_enter io_uring_register userfaultfd bpf perf_event_open
    unshare setns mount umount2 move_mount open_tree fsopen fsconfig fsmount fspick mount_setattr pivot_root chroot
    syslog kexec_load init_module finit_module delete_module""".split()


class Refused(Exception):
    """What came out of the sandbox is not what was asked for, or did not come. Holds the problem."""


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


def seccomp():
    """Returns an open file with the filter for bubblewrap that refuses what is FORBIDDEN."""
    library = ctypes.CDLL("libseccomp.so.2", use_errno=True)
    library.seccomp_init.restype = ctypes.c_void_p
    library.seccomp_init.argtypes = [ctypes.c_uint32]
    library.seccomp_rule_add_array.argtypes = [ctypes.c_void_p, ctypes.c_uint32, ctypes.c_int, ctypes.c_uint,
                                               ctypes.c_void_p]
    library.seccomp_export_bpf.argtypes = [ctypes.c_void_p, ctypes.c_int]
    allow, refuse = 0x7fff0000, 0x00050000 | errno.EPERM
    rules = library.seccomp_init(allow)
    if not rules:
        raise OSError("no filter")
    for name in FORBIDDEN:
        call = library.seccomp_syscall_resolve_name(name.encode())
        # This computer's kind may not have it.
        if call != -1 and library.seccomp_rule_add_array(rules, refuse, call, 0, None) != 0:
            raise OSError(f"no filter for {name}")
    file = os.memfd_create("filter")
    if library.seccomp_export_bpf(rules, file) != 0:
        raise OSError("no filter")
    return file


class Sandbox:
    """inside.py with one file, in bubblewrap."""

    def __init__(self, file):
        here = os.path.dirname(os.path.abspath(__file__))
        self.file = file
        self.filter = seccomp()
        self.command = [
            "/usr/bin/bwrap", "--unshare-all", "--unshare-user", "--disable-userns", "--die-with-parent",
            "--new-session", "--cap-drop", "ALL", "--clearenv", "--setenv", "PATH", "/usr/bin",
            "--setenv", "LANG", "C.UTF-8", "--setenv", "HOME", "/tmp", "--ro-bind", "/usr", "/usr", "--symlink", "usr/lib64", "/lib64",
            "--symlink", "usr/lib", "/lib", "--symlink", "usr/bin", "/bin", "--ro-bind-try", "/etc/fonts", "/etc/fonts",
            "--ro-bind-try", "/etc/ld.so.cache", "/etc/ld.so.cache", "--dev", "/dev", "--tmpfs", "/tmp",
            "--ro-bind", os.path.join(here, "inside.py"), "/run/inside.py",
            # Bound, since an open file can have its times and rights changed.
            "--ro-bind-fd", str(file), "/run/file.pdf", "--seccomp", str(self.filter), "--chdir", "/",
            "/usr/bin/python3", "-I", "/run/inside.py", "/run/file.pdf"]
        self.process = None

    def start(self):
        """Begins a new sandbox."""
        def limit():
            resource.setrlimit(resource.RLIMIT_AS, (MOST_MEMORY, MOST_MEMORY))

        os.lseek(self.filter, 0, os.SEEK_SET)
        self.process = subprocess.Popen(self.command, stdin=subprocess.PIPE, stdout=subprocess.PIPE, bufsize=0,
                                        stderr=subprocess.DEVNULL, pass_fds=(self.file, self.filter), preexec_fn=limit)
        os.set_blocking(self.process.stdin.fileno(), False)
        self.waiting = bytearray()

    def stop(self):
        """Ends it, without waiting for anything that it could keep open."""
        if self.process:
            self.process.kill()
            self.process.stdin.close()
            self.process.stdout.close()
            self.process.wait()
            self.process = None

    def write(self, data, until):
        """Hands over a request. One that is not taken in time is refused."""
        while data:
            _, ready, _ = select.select([], [self.process.stdin], [], max(0, until - time.monotonic()))
            if not ready:
                raise Refused("slow")
            data = data[os.write(self.process.stdin.fileno(), data):]

    def more(self, until):
        """Waits for more of an answer."""
        ready, _, _ = select.select([self.process.stdout], [], [], max(0, until - time.monotonic()))
        if not ready:
            raise Refused("slow")
        data = os.read(self.process.stdout.fileno(), 1 << 20)
        if not data:
            raise Refused("broken")
        self.waiting += data

    def ask(self, request, expected=0):
        """Returns the answer and its bytes, of which there are to be as many as expected."""
        if not self.process:
            self.start()
        until = time.monotonic() + PATIENCE
        try:
            self.write(json.dumps(request).encode() + b"\n", until)
            seen = 0
            while (end := self.waiting.find(b"\n", seen)) < 0:
                seen = len(self.waiting)
                if seen > MOST_TEXT:
                    raise Refused("broken")
                self.more(until)
            answer = json.loads(self.waiting[:end])
            del self.waiting[:end + 1]
            size = answer.pop("bytes", None) if isinstance(answer, dict) else None
            if type(size) is not int or size not in (0, expected):
                raise Refused("broken")
            while len(self.waiting) < size:
                self.more(until)
            data = bytes(self.waiting[:size])
            del self.waiting[:size]
            if self.waiting:
                raise Refused("broken")
            return answer, data
        except (OSError, ValueError, RecursionError) as error:
            raise Refused("broken") from error


class Reader:
    """Answers the requests, and begins again after one that went wrong."""

    def __init__(self, file, folder):
        self.sandbox = Sandbox(file)
        self.folder = tempfile.mkdtemp(dir=folder)
        self.password = None
        self.pages = []
        self.drawn = 0

    def ask(self, request, expected=0):
        """Asks the sandbox, a new one that opens the file first when the last one was ended."""
        begun = self.sandbox.process is not None
        try:
            if not begun and request["do"] != "open":
                self.sandbox.ask({"do": "open", "password": self.password})
            answer, data = self.sandbox.ask(request, expected)
        except Refused:
            self.sandbox.stop()
            raise
        if "problem" in answer:
            raise Refused("password" if answer["problem"] == "password" else "broken")
        return answer, data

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
            return self.open(request.get("password") or None)
        page = request["page"]
        if not isinstance(page, int) or not 0 <= page < len(self.pages):
            raise Refused("broken")
        return getattr(self, name)(page, request)

    def open(self, password):
        """Opens the document, with a password when it is not None."""
        answer, _ = self.ask({"do": "open", "password": password})
        pages = answer.get("pages")
        if not isinstance(pages, list) or not 0 < len(pages) <= MOST_PAGES:
            raise Refused("broken")
        for size in pages:
            if not isinstance(size, list) or len(size) != 2:
                raise Refused("broken")
        self.pages = [[number(side, 0.01) for side in size] for size in pages]
        self.password = password
        return {"pages": self.pages, "title": text(answer.get("title"))}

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
        """Returns where a text is on a page."""
        answer, _ = self.ask({"do": "find", "page": page, "text": request["text"]})
        return {"areas": areas(answer.get("areas"))}


def main(path, folder):
    """Answers until there are no more requests."""
    resource.setrlimit(resource.RLIMIT_CORE, (0, 0))
    # The window ends it so. What is below is still to be cleared away then.
    signal.signal(signal.SIGTERM, lambda *_: sys.exit())
    reader, problem = None, "missing"
    try:
        # Not waiting for a pipe that nobody writes to.
        file = os.open(path, os.O_RDONLY | os.O_CLOEXEC | os.O_NONBLOCK)
        if stat.S_ISREG(os.fstat(file).st_mode):
            problem = "sandbox"
            if os.access("/usr/bin/bwrap", os.X_OK):
                reader = Reader(file, folder)
    except OSError as error:
        print(error, file=sys.stderr)
    try:
        for line in sys.stdin:
            try:
                answer = reader.answer(json.loads(line)) if reader else {"problem": problem}
            except Refused as refused:
                answer = {"problem": str(refused)}
            print(json.dumps(answer), flush=True)
    finally:
        if reader:
            reader.sandbox.stop()
            shutil.rmtree(reader.folder, ignore_errors=True)


if __name__ == "__main__":
    main(*sys.argv[1:])
