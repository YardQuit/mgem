#!/usr/bin/python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Sends the prompt from one made-up account to others by a real ssh and sshd, all in one container: root runs
tests/prompt_send.py FOLDER, where helpers/build.sh put the programs. It wants Bash, Python, ssh and sshd, no network,
and two small disks: /noexec, from which nothing can be run, and /small, of 3 MB."""
import fcntl
import hashlib
import os
import pty
import pwd
import re
import select
import shutil
import signal
import struct
import subprocess
import sys
import termios
import time

sys.dont_write_bytecode = True
import made_up_terminal
from made_up_terminal import Terminal, check

if subprocess.run(["bash", os.path.join(os.path.dirname(os.path.abspath(__file__)), "container.sh")]).returncode:
    sys.exit(2)
tests = os.path.dirname(os.path.abspath(__file__))
built = os.path.abspath(sys.argv[1])
alpine = os.path.exists("/etc/alpine-release")
SSHD = shutil.which("sshd", path="/usr/sbin:/usr/bin")
SYSTEM = "PS1='[\\u@\\h \\W]\\$ '\n"


def write(path, text, mode=0o644, owner=None):
    with open(path, "w") as file:
        file.write(text)
    os.chmod(path, mode)
    if owner:
        os.chown(path, owner.pw_uid, owner.pw_gid)


def run(*words, **how):
    return subprocess.run(words, check=True, capture_output=True, text=True, timeout=60, **how).stdout


def account(name, shell="/bin/bash", home=None):
    """Makes an account as the system does, which may log in with the key of "here" and with a password."""
    home = home or "/home/" + name
    if shutil.which("useradd"):
        run("useradd", "--create-home", "--home-dir", home, "--shell", shell, name)
    else:
        run("adduser", "-D", "-h", home, "-s", shell, name)
    run("chpasswd", input=f"{name}:secret {name}\n")
    made = pwd.getpwnam(name)
    if name != "here":
        os.mkdir(home + "/.ssh", 0o700)
        os.chown(home + "/.ssh", made.pw_uid, made.pw_gid)
        write(home + "/.ssh/authorized_keys", key, 0o600, made)
    return made


def words_for(who, *words):
    """The command that runs another as this account, with its home as the folder."""
    made = pwd.getpwnam(who)
    return [sys.executable, "-Ic", "import os, sys; n = int(sys.argv[1]); os.setgroups([]); os.setgid(int(sys.argv[2])); "
            "os.setuid(n); os.chdir(sys.argv[3]); os.execvp(sys.argv[4], sys.argv[4:])",
            str(made.pw_uid), str(made.pw_gid), made.pw_dir, *words]


def environment(who):
    made = pwd.getpwnam(who)
    return {"HOME": made.pw_dir, "USER": who, "LOGNAME": who, "SHELL": made.pw_shell, "TERM": "xterm-256color",
            "PATH": "/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin", "LANG": "C.UTF-8"}


def converse(words, answers, who="here", most=60, until=None):
    """Runs a command on a terminal and gives each answer when its question, a pattern, has come. Returns all that was
    shown and the code. An answer that is a function is called with the terminal."""
    pid, fd = pty.fork()
    if pid == 0:
        command = words_for(who, *words)
        os.execvpe(command[0], command, environment(who))
    fcntl.ioctl(fd, termios.TIOCSWINSZ, struct.pack("HHHH", 40, 200, 0, 0))
    seen, looked, end = "", 0, time.time() + most
    waiting = list(answers)
    while time.time() < end:
        if select.select([fd], [], [], 0.05)[0]:
            try:
                got = os.read(fd, 65536)
            except OSError:
                break
            if not got:
                break
            seen += got.decode(errors="replace")
        if waiting and (found := re.search(waiting[0][0], seen[looked:])):
            looked += found.end()
            answer = waiting.pop(0)[1]
            answer(fd) if callable(answer) else os.write(fd, answer.encode())
    else:
        os.kill(pid, signal.SIGKILL)
        seen += " TOO SLOW"
    os.close(fd)
    code = os.waitstatus_to_exitcode(os.waitpid(pid, 0)[1])
    return seen.replace("\r\n", "\n"), code, [one[0] for one in waiting]


def send(*words, answers=(), **how):
    return converse(["sh", mgem, "prompt", "send", *words], answers, **how)


def tree(who):
    """What is in the home folder, without what shells write there by themselves."""
    home = pwd.getpwnam(who).pw_dir
    found = {}
    for folder, folders, files in os.walk(home):
        for name in folders + files:
            path = os.path.join(folder, name)
            if name == ".bash_history" or name == ".ash_history":
                continue
            try:
                about = os.lstat(path)
                text = open(path, "rb").read() if os.path.isfile(path) and not os.path.islink(path) else b""
            except FileNotFoundError:
                # It is being cleaned up.
                continue
            found[os.path.relpath(path, home)] = (about.st_mode, about.st_uid, text)
    return found


def settled(who, before, most=10):
    """Whether the home folder is as it was before, a moment later if need be."""
    end = time.time() + most
    while tree(who) != before and time.time() < end:
        time.sleep(0.1)
    now = tree(who)
    return sorted(name for name in {*now, *before} if now.get(name) != before.get(name))


def running():
    """The ssh and mgem-prompt that are still there, a moment later if need be."""
    end = time.time() + 10
    while True:
        found = []
        for number in filter(str.isdigit, os.listdir("/proc")):
            try:
                words = open(f"/proc/{number}/cmdline").read().split("\0")
            except OSError:
                continue
            if any(word.endswith(("/ssh", "/mgem-prompt")) for word in words[:2]):
                found.append(" ".join(words))
        if not found or time.time() > end:
            return found
        time.sleep(0.1)


def login(computer, **how):
    return Terminal(words_for("here", "ssh", "-t", computer), environment("here"), "/", quiet=1, most=20, **how)


# The computer that sends, as the packages set it up, but for the file that loads the prompt for every account: both
# computers are this one.
os.makedirs("/usr/libexec", exist_ok=True)
for name in os.listdir(built):
    if name.startswith("mgem-prompt"):
        shutil.copy(os.path.join(built, name), "/usr/libexec/" + name)
mgem = os.path.join(os.path.dirname(tests), "bin/mgem")
key = ""
here = account("here")
ssh_folder = here.pw_dir + "/.ssh"
os.mkdir(ssh_folder, 0o700)
run("ssh-keygen", "-q", "-t", "ed25519", "-N", "", "-C", "made up", "-f", ssh_folder + "/id_ed25519")
key = open(ssh_folder + "/id_ed25519.pub").read()
there = account("there")
account("noexec", home="/noexec/home")
account("small", home="/small/home")
account("other", shell="/bin/sh")
run("ssh-keygen", "-q", "-t", "ed25519", "-N", "", "-f", "/etc/ssh/made_up")
os.makedirs("/run/sshd", exist_ok=True)
write("/etc/ssh/made_up_config", "Port 2222\nListenAddress 127.0.0.1\nHostKey /etc/ssh/made_up\nPidFile none\n"
      "PermitRootLogin yes\nPasswordAuthentication yes\nKbdInteractiveAuthentication no\nLogLevel ERROR\nMaxSessions 1\n")
server = subprocess.Popen([SSHD, "-D", "-f", "/etc/ssh/made_up_config"], stderr=subprocess.DEVNULL)
# A connection that takes so many bytes from here, and no more after that.
write("/stall.py", """import os, select, socket, sys
far, left = socket.create_connection(("127.0.0.1", 2222)), int(sys.argv[1])
while True:
    for end in select.select([far] + ([0] if left > 0 else []), [], [])[0]:
        got = far.recv(65536) if end is far else os.read(0, min(left, 65536))
        if not got: sys.exit()
        if end is far: os.write(1, got)
        else: far.sendall(got); left -= len(got)
""")
config = "".join(f"Host {name}\n  User {who}\n  HostName 127.0.0.1\n  Port 2222\n{more}" for name, who, more in [
    ("nas", "there", ""), ("asks", "there", "  PubkeyAuthentication no\n"), ("noexec", "noexec", ""),
    ("small", "small", ""), ("other", "other", ""), ("root", "root", ""),
    ("stalls", "there", f"  ProxyCommand {sys.executable} -I /stall.py 400000\n"),
    ("busy", "there", "  RemoteCommand sleep 60\n  RequestTTY yes\n  LocalForward 2222 127.0.0.1:1\n  ForwardAgent yes\n"
     "  PermitLocalCommand yes\n  LocalCommand touch /tmp/local-command\n"),
    ("loud", "there", "  LogLevel DEBUG3\n")])
write(ssh_folder + "/config", config, 0o600)
run("chown", "-R", f"{here.pw_uid}:{here.pw_gid}", ssh_folder)
run("chpasswd", input="root:secret root\n")
os.makedirs("/root/.ssh", 0o700, exist_ok=True)
write("/root/.ssh/authorized_keys", key, 0o600)
os.makedirs(here.pw_dir + "/.config/mgem")
write(here.pw_dir + "/.config/mgem/settings.json", '{"promptFolders": 1, "wallpaper": "/home/here/private.png"}')
run("chown", "-R", f"{here.pw_uid}:{here.pw_gid}", here.pw_dir + "/.config")
for _ in range(100):
    if subprocess.run(["ssh-keyscan", "-p", "2222", "127.0.0.1"], capture_output=True).stdout:
        break
    time.sleep(0.1)
clean = tree("there")

# By password, with the question about the fingerprint, as the first time is.
out, code, left = send("asks", answers=[(r"\(yes/no[^)]*\)\? ", "yes\n"), ("password: ", "secret there\n"),
                                            (r"Do this on asks\? \[y/N\] ", "n\n")])
check("the fingerprint and the password are asked by ssh, each once",
      [left, out.count("password: "), out.count("yes/no")], [[], 1, 1])
early, early_code, early_left = send("nas", answers=[("Sending the program", "y\n"), (r"Do this on nas\? \[y/N\] ", "n\n")])
check("what is typed before the question is no answer", [early_code, early_left, "Nothing is changed." in early,
      settled("there", clean)], [0, [], True, []])
check("a no changes nothing", [code, "Nothing is changed." in out, settled("there", clean)], [0, True, []])
check("it shows the files and the line first", [text in out.split("Do this")[0] for text in
      ("~/.local/bin/mgem-prompt", "~/.local/share/mgem/mgem-prompt.sh", "~/.config/mgem/prompt.json",
       "if [ -r ~/.local/share/mgem/mgem-prompt.sh ]; then")], [True] * 4)
out, code, left = send("asks", answers=[("password: ", "wrong\n"), ("password: ", "secret there\n"), (r"\[y/N\] ", "y\n")])
check("a wrong password can be given again, and a yes installs it", [code, left], [0, []])
check("ssh's own word of it is shown", "Permission denied, please try again." in out, True)
told = "~/.bash_profile:" in out if alpine else "Each new Bash has it" in out
check("and it says what comes of it", told, True)
if not told:
    print(out)
if alpine:
    write(there.pw_dir + "/.bash_profile", ". ~/.bashrc\n", owner=there)
    clean = {**clean, **{".bash_profile": tree("there")[".bash_profile"]}}
check("only the settings of the prompt are sent", ["wallpaper" in open(there.pw_dir + "/.config/mgem/prompt.json").read(),
      '"promptFolders": 1' in open(there.pw_dir + "/.config/mgem/prompt.json").read()], [False, True])

s = login("nas")
host = os.uname().nodename.split(".")[0]
check("a login has the prompt, over SSH and by the settings sent", [s.screen.text()[-3].endswith(f"remote shell on {host}"),
      s.screen.text()[-2:]], [True, ["~", "❯"]])
check("a folder", s.run("mkdir -p /tmp/a/b; cd /tmp/a/b")[-2:], ["…/b", "❯"])
check("no error is shown", [line for line in s.screen.text() if "rror" in line], [])
# While a shell uses it, it is replaced.
out, code, _ = send("nas", "--yes")
check("the same again changes nothing", [code, "installed already" in out], [0, True])
program = there.pw_dir + "/.local/bin/mgem-prompt"
record = there.pw_dir + "/.local/share/mgem/prompt-installed"
sent = open(program, "rb").read()
old = sent + b"old"
open(program, "wb").write(old)
text = open(record).read()
write(record, text.replace(hashlib.sha256(sent).hexdigest(), hashlib.sha256(old).hexdigest()))
out, code, _ = send("--yes", "nas")
check("an older one is replaced", [code, "mgem-prompt (replaced)" in out, open(program, "rb").read() == sent], [0, True, True])
check("and the open shell goes on", s.run("true")[-1:], ["❯"])
out, code, _ = send("nas", "--remove")
check("it is taken away, without a question", [code, out.count("(removed)"), settled("there", clean)], [0, 4, []])
found = s.run("true")
check("the open shell has the prompt of the system", [found[-1][-1:], "rror" in " ".join(found)], ["$", False])
s.close()
out, code, _ = send("nas", "--remove")
check("again there is nothing to take away", [code, "is not installed" in out], [0, True])

# What cannot be.
out, code, _ = send("noexec", "--yes")
check("a home folder that nothing can be run from",
      [code, "noexec" in out, "Nothing is changed" in out, os.path.exists("/noexec/home/.local")],
      [1, True, True, False])
before = tree("small")
out, code, _ = send("small", "--yes")
check("a full disk", [code, "no room left" in out, "Nothing is changed" in out, settled("small", before)], [1, True, True, []])
out, code, _ = send("root", "--yes")
check("root", [code, "root's shell" in out, os.path.exists("/root/.local/bin/mgem-prompt")], [1, True, False])
before = tree("other")
out, code, _ = send("other", "--yes")
check("another login shell is told", [code, "The login shell of this account is /bin/sh" in out], [0, True])
send("other", "--remove")
check("and it goes there too", settled("other", before), [])
out, code, _ = send("nas.invalid", "--yes")
check("a computer that is not there", [code, "was not reached" in out, "Nothing is changed" in out], [1, True, True])
for name in ("-oProxyCommand=touch /tmp/pwned", "a;touch /tmp/pwned", "$(touch /tmp/pwned)", "x@-oProxyCommand=touch"):
    out, code, _ = send(name, "--yes")
    check(f"no option and no command: {name}", [code, "the name of a computer" in out], [1, True])
check("nothing of them was run", os.path.exists("/tmp/pwned"), False)
found = subprocess.run(words_for("here", "sh", mgem, "prompt", "send", "nas"), env=environment("here"), text=True,
                       stdin=subprocess.DEVNULL, capture_output=True, timeout=30)
check("without a terminal it wants --yes", [found.returncode, "--yes" in found.stderr], [1, True])
out, code, _ = send("busy", "--yes")
check("what the settings of ssh run or open otherwise does not stand in the way", [code, settled("there", clean) != [],
      os.path.exists("/tmp/local-command")], [0, True, False])
send("nas", "--remove")
out, code, _ = send("loud", "--yes")
check("nor does an ssh that tells all that it does", [code, "debug3: " in out, "more than it should" in out], [0, True, False])
send("nas", "--remove")
check("and nothing is left", settled("there", clean), [])

# A ~/.bashrc that writes something, is a link, closed or open-ended.
rc = there.pw_dir + "/.bashrc"
usual = open(rc).read() if os.path.exists(rc) else None
write(rc, "printf 'Hello '\n" + SYSTEM, owner=there)
before = tree("there")
out, code, _ = send("nas", "--yes")
check("one that writes without ending the line", [code, "is installed" in out], [0, True])
send("nas", "--remove")
check("and it is as it was", settled("there", before), [])
os.mkdir(there.pw_dir + "/dotfiles")
os.chown(there.pw_dir + "/dotfiles", there.pw_uid, there.pw_gid)
# A group that the account is in, and one that it is not in, whose rights nobody else may get.
with open("/etc/group", "a") as file:
    file.write("team:x:4242:there\n")
for group, wanted in [(4242, (4242, 0o664)), (4243, (there.pw_gid, 0o604))]:
    write(rc, SYSTEM, 0o664, there)
    os.chown(rc, there.pw_uid, group)
    os.chmod(rc, 0o664)
    send("nas", "--yes")
    about = os.stat(rc)
    check(f"the group {group} of ~/.bashrc", ("MGEM" in open(rc).read(), about.st_gid, about.st_mode & 0o7777), (True, *wanted))
    send("nas", "--remove")
for what, text, mode, wanted in [("open-ended", "echo 'x\n", 0o644, "nothing can be added to"),
                                 ("write-protected", "", 0o444, "is write-protected")]:
    write(rc, text, mode, there)
    before = tree("there")
    out, code, _ = send("nas", "--yes")
    check(f"a ~/.bashrc that is {what}", [code, wanted in out, settled("there", before)], [1, True, []])
os.remove(rc)
write(there.pw_dir + "/dotfiles/bashrc", SYSTEM, 0o600, there)
os.symlink("dotfiles/bashrc", rc)
before = tree("there")
out, code, _ = send("nas", "--yes")
check("one that is a link", [code, "~/dotfiles/bashrc" in out, os.readlink(rc), "MGEM" in open(rc).read()],
      [0, True, "dotfiles/bashrc", True])
send("nas", "--remove")
check("and is as it was", settled("there", before), [])
write(rc, SYSTEM + "PS1='mine> '\n")
out, code, _ = send("nas", "--yes")
check("a prompt of one's own is told of", [code, "a prompt of its own, which stays" in out], [0, True])
s = login("nas")
check("and stays", s.screen.text()[-1], "mine>")
s.close()
send("nas", "--remove")
os.remove(rc)
shutil.rmtree(there.pw_dir + "/dotfiles")
if usual is not None:
    write(rc, usual, owner=there)
check("all is as at first", settled("there", clean), [])

# C-c.
def stop(fd):
    os.write(fd, b"\x03")


def stop_later(fd):
    time.sleep(2)
    stop(fd)


for what, computer, answers in [("at the password", "asks", [("password: ", stop)]),
                                ("at the question", "nas", [(r"\[y/N\] ", stop)]),
                                ("while the program is sent", "stalls", [("Sending the program", stop_later)])]:
    out, code, left = send(computer, answers=answers, most=20)
    check(f"C-c {what}", [code, left, "Nothing is changed" in out, settled("there", clean)], [1, [], True, []])
    check("leaves nothing running", running(), [])

# Killed outright on the way, as when the computer that sends goes off.
def killed(fd):
    time.sleep(2)
    for number in filter(str.isdigit, os.listdir("/proc")):
        try:
            words = open(f"/proc/{number}/cmdline").read().split("\0")
        except OSError:
            continue
        if words[0] in ("/usr/bin/ssh", "ssh") or words[0].endswith("mgem-prompt") and "send" in words:
            os.kill(int(number), signal.SIGKILL)


out, code, _ = send("stalls", answers=[("Sending the program", killed)], most=20)
check("killed on the way, nothing is left there", settled("there", clean), [])

# With the package there as well, one prompt.
send("nas", "--yes")
os.makedirs("/etc/profile.d", exist_ok=True)
shutil.copy(os.path.dirname(tests) + "/helpers/cmd/mgem-prompt/mgem-prompt.sh", "/etc/profile.d/zz-mgem-prompt.sh")
s = login("nas")
check("with the package there too it is one prompt", [s.screen.text()[-2:], s.run("echo ${PROMPT_COMMAND[*]}")[0].count("_mgem")],
      [["~", "❯"], 1])
s.close()
before = tree("there")
out, code, _ = send("nas", "--yes")
check("and sending says so", [code, "already, for every account" in out, settled("there", before)], [0, True, []])
out, code, _ = send("nas", "--remove")
check("what was sent before can still go", [code, settled("there", clean)], [0, []])

server.terminate()
sys.exit(made_up_terminal.failed > 0)
