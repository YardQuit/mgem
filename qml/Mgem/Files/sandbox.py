# SPDX-License-Identifier: GPL-3.0-or-later
"""Runs a script of ours that reads what came from outside, such as a PDF, a signature or a key, in a sandbox by
bubblewrap: without the network, and with no files but the system's own, the one that it is for and those that are
named. Nothing that comes out is to be trusted."""
import ctypes
import errno
import json
import os
import resource
import select
import subprocess
import time

# Seconds for one answer, after which the sandbox is ended and begun again.
PATIENCE = 20
# Seconds to write the document anew.
LONG_PATIENCE = 300
# Bytes for the sandbox, and for one line of an answer.
MOST_MEMORY = 4_000_000_000
MOST_TEXT = 8_000_000
# What the sandbox may not ask of the kernel: to look into other processes, to use its store of keys, and
# to reach anything through sockets, which do not all belong to the network.
FORBIDDEN = """ptrace process_vm_readv process_vm_writev process_madvise pidfd_getfd pidfd_open kcmp keyctl add_key
    request_key socket socketpair io_uring_setup io_uring_enter io_uring_register userfaultfd bpf perf_event_open
    unshare setns mount umount2 move_mount open_tree fsopen fsconfig fsmount fspick mount_setattr pivot_root chroot
    syslog kexec_load init_module finit_module delete_module""".split()


class Refused(Exception):
    """What came out of the sandbox is not what was asked for, or did not come. Holds the problem, and more to
    answer with it."""

    def __init__(self, problem, **more):
        super().__init__(problem)
        self.more = more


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


def wait(files, until, writing=False):
    """Waits until one of the files can be read, or written to."""
    ready = select.select([] if writing else files, files if writing else [], [], max(0, until - time.monotonic()))
    if not any(ready):
        raise Refused("slow")


class Sandbox:
    """A script with one file, in bubblewrap. The script is named by its whole path. The file can be None for one that
    needs none. It gets the words after the path of the file, and has room for so many bytes of files of its own, which
    are in memory. It can read the files or folders that "beside" names, each by its name in /run. With "named" the person
    has a made-up name there, without which some programs end."""

    def __init__(self, file, script, *words, room=100_000_000, beside=None, named=False):
        self.file, inside = file, "/run/" + os.path.basename(script)
        self.filter, self.users = seccomp(), os.memfd_create("users") if named else None
        if named:
            os.write(self.users, f"someone:x:{os.getuid()}:{os.getgid()}::/tmp:/usr/bin/false\n".encode())
        self.command = [
            "/usr/bin/bwrap", "--unshare-all", "--unshare-user", "--disable-userns", "--die-with-parent",
            "--new-session", "--cap-drop", "ALL", "--clearenv", "--setenv", "PATH", "/usr/bin",
            "--setenv", "LANG", "C.UTF-8", "--setenv", "HOME", "/tmp", "--ro-bind", "/usr", "/usr",
            "--symlink", "usr/lib64", "/lib64", "--symlink", "usr/lib", "/lib", "--symlink", "usr/bin", "/bin",
            "--ro-bind-try", "/etc/fonts", "/etc/fonts", "--ro-bind-try", "/etc/ld.so.cache", "/etc/ld.so.cache",
            "--dev", "/dev", "--size", str(room), "--tmpfs", "/tmp",
            "--ro-bind", script, inside,
            *(word for name, path in (beside or {}).items() for word in ("--ro-bind-try", path, "/run/" + name)),
            *(["--ro-bind-data", str(self.users), "/etc/passwd"] if named else []),
            "--seccomp", str(self.filter), "--remount-ro", "/dev", "--remount-ro", "/", "--chdir", "/",
            "/usr/bin/python3", "-I", inside, *(["/run/file.pdf"] if file is not None else []), *words]
        self.process = None

    def way(self):
        """Returns the option that brings the file in. It is bound, since an open file can have its times and rights
        changed. One that another program has put a new one in the place of has no name to bind it by, and is
        copied."""
        try:
            named = os.path.samestat(os.stat(os.readlink(f"/proc/self/fd/{self.file}")), os.fstat(self.file))
        except OSError:
            named = False
        os.lseek(self.file, 0, os.SEEK_SET)
        return "--ro-bind-fd" if named else "--ro-bind-data"

    def start(self):
        """Begins a new sandbox."""
        def limit():
            resource.setrlimit(resource.RLIMIT_AS, (MOST_MEMORY, MOST_MEMORY))

        command, files = self.command, [self.filter, *([self.users] if self.users is not None else [])]
        for file in files:
            os.lseek(file, 0, os.SEEK_SET)
        if self.file is not None:
            at = command.index("--seccomp")
            command = [*command[:at], self.way(), str(self.file), "/run/file.pdf", *command[at:]]
            files.append(self.file)
        self.process = subprocess.Popen(command, stdin=subprocess.PIPE, stdout=subprocess.PIPE, bufsize=0,
                                        stderr=subprocess.DEVNULL, pass_fds=files, preexec_fn=limit)
        os.set_blocking(self.process.stdin.fileno(), False)
        self.waiting = bytearray()

    def kill(self):
        """Ends it while something else may be waiting for its answer, which is then refused. It is still to be stopped
        after that."""
        self.process.kill()

    def stop(self):
        """Ends it, without waiting for anything that it could keep open."""
        if self.process:
            self.process.kill()
            self.process.stdin.close()
            self.process.stdout.close()
            self.process.wait()
            self.process = None

    def end(self):
        """Ends it for good."""
        self.stop()
        os.close(self.filter)
        if self.users is not None:
            os.close(self.users)

    def write(self, data, until):
        """Hands over a request. One that is not taken in time is refused."""
        while data:
            wait([self.process.stdin], until, writing=True)
            data = data[os.write(self.process.stdin.fileno(), data):]

    def pour(self, request, most, patience=LONG_PATIENCE):
        """Hands over the only request there is, and yields what comes out until the script ends, at most so many
        bytes, for so many seconds. It is whole only if this comes to its end."""
        self.start()
        until = time.monotonic() + patience
        try:
            self.write(json.dumps(request).encode() + b"\n", until)
            while True:
                wait([self.process.stdout], until)
                data = os.read(self.process.stdout.fileno(), 1 << 20)
                if not data:
                    break
                most -= len(data)
                if most < 0:
                    raise Refused("broken")
                yield data
            if self.process.wait(max(0.1, until - time.monotonic())) != 0:
                raise Refused("broken")
        except BrokenPipeError as error:
            raise Refused("broken") from error
        except subprocess.TimeoutExpired as error:
            raise Refused("slow") from error
        finally:
            self.end()

    def told(self, request, most, patience=LONG_PATIENCE):
        """Returns what the script tells about the only request there is, as in pour()."""
        try:
            answer = json.loads(b"".join(self.pour(request, most, patience)))
        except (ValueError, RecursionError) as error:
            raise Refused("broken") from error
        if not isinstance(answer, dict):
            raise Refused("broken")
        return answer

    def more(self, until):
        """Waits for more of an answer."""
        wait([self.process.stdout], until)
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
