#!/usr/bin/python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Tries the prompt in containers as Toolbox and Distrobox make them, of the images of Fedora, Ubuntu, Debian and
Arch that are there: tests/bash_prompt_containers.py FOLDER, where helpers/build.sh put the program. It runs on the
computer, with Podman. The containers are thrown away and see a made-up home and a made-up /run/host, and nothing
else of the computer."""
import os
import shutil
import subprocess
import sys
import tempfile

sys.dont_write_bytecode = True
import made_up_terminal
from made_up_terminal import Terminal, check

IMAGES = ["registry.fedoraproject.org/fedora-toolbox:45", "registry.fedoraproject.org/fedora-toolbox:44",
          "docker.io/library/ubuntu:22.04", "docker.io/library/ubuntu:24.04", "docker.io/library/debian:12",
          "docker.io/library/archlinux:latest"]
here = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
built = os.path.abspath(sys.argv[1]) + "/mgem-prompt"
work = tempfile.mkdtemp()
home, host = work + "/home", work + "/host"
os.makedirs(home + "/repo/.git")
os.makedirs(home + "/.config/mgem")
os.makedirs(host + "/etc/profile.d")
os.makedirs(host + "/usr/libexec")
shutil.copy(here + "/helpers/cmd/mgem-prompt/mgem-prompt.sh", host + "/etc/profile.d/zz-mgem-prompt.sh")
shutil.copy(built, host + "/usr/libexec/mgem-prompt")


def write(path, text):
    with open(path, "w") as file:
        file.write(text)


write(home + "/repo/.git/HEAD", "ref: refs/heads/main\n")
write(home + "/.config/mgem/settings.json", '{"promptFolders": 1}')
# As Fedora's own, and the line that the Control Panel puts there.
write(home + "/.bash_profile", "[ -f ~/.bashrc ] && . ~/.bashrc\n")
write(home + "/.bashrc", "if [ -f /etc/bashrc ]; then . /etc/bashrc; fi\n")
subprocess.run([built, "toolboxes", "on"], env={"HOME": home}, check=True, capture_output=True, timeout=10)


def enter(image, mounts=(), env=(), user=None, shell=("bash", "-l")):
    """A shell, at login unless told otherwise, in a container of its own, with the mounts that Toolbox gives its containers."""
    args = ["podman", "run", "--rm", "--interactive", "--tty", "--privileged", "--network=none", "--pull=never",
            "--timeout=120", "--userns=keep-id", "--name", f"mgem-prompt-{os.getpid()}", "--security-opt",
            "label=disable", "--volume", f"{home}:/home/made-up", "--volume", f"{host}:/run/host:ro",
            "--env", "HOME=/home/made-up", "--env", "TERM=xterm-256color", "--workdir", "/home/made-up"]
    if user is not None:
        args += ["--user", str(user)]
    for one in mounts:
        args += ["--volume", one]
    for one in env:
        args += ["--env", one]
    return Terminal(args + [image, *shell], dict(os.environ), work, quiet=1, most=60)


def leave(terminal):
    os.write(terminal.fd, b"exit\n")
    terminal.read(most=3)
    terminal.close()


toolbox = work + "/toolboxenv"
write(toolbox, "")
for image in IMAGES:
    name = image.rsplit("/", 1)[1]
    if subprocess.run(["podman", "image", "exists", image], timeout=30).returncode:
        print("SKIP", name, "is not there")
        continue
    mounts = [f"{toolbox}:/run/.toolboxenv:ro"]
    if os.path.exists("/etc/profile.d/toolbox.sh"):
        mounts.append("/etc/profile.d/toolbox.sh:/etc/profile.d/toolbox.sh:ro")
    s = enter(image, mounts, ["TOOLBOX_PATH=/usr/bin/toolbox"])
    tag = f"mgem-prompt-{os.getpid()} [toolbox]"
    check(f"{name}: the prompt and its container tag", s.screen.text()[-3:], [tag, "~", "❯"])
    check(f"{name}: the branch, and the settings of the home", s.run("cd repo")[-2:], ["…/repo on Y main", "❯"])
    check(f"{name}: a failure", [s.run("false")[-1], "\x1b[1;31m❯" in s.raw], ["❯", True])
    if s.run("complete -p -D >/dev/null 2>&1; echo $?")[0] == "0":
        s.screen.__init__(120)
        s.keys("ls --recu\t")
        check(f"{name}: Tab completes with bash-completion", "ls --recursive" in " ".join(s.screen.text()), True)
        s.keys("\x15")
    else:
        print("SKIP", name, "has no bash-completion")
    check(f"{name}: sh reads the file without harm",
          s.run("sh -c '. /run/host/etc/profile.d/zz-mgem-prompt.sh; echo sh=$?'")[0], "sh=0")
    leave(s)

image = IMAGES[0]
if not subprocess.run(["podman", "image", "exists", image], timeout=30).returncode:
    s = enter(image, env=["CONTAINER_ID=box"])
    check("a Distrobox is told apart", s.screen.text()[-3], f"mgem-prompt-{os.getpid()} [distrobox]")
    leave(s)
    s = enter(image, user=0)
    check("root's shell keeps the system's prompt", "❯" in " ".join(s.screen.text()), False)
    leave(s)
    # As the package installs it, with the system's own /etc/profile and /etc/bashrc, and no line in ~/.bashrc.
    installed = [f"{host}/etc/profile.d/zz-mgem-prompt.sh:/etc/profile.d/zz-mgem-prompt.sh:ro",
                 f"{host}/usr/libexec/mgem-prompt:/usr/libexec/mgem-prompt:ro"]
    write(home + "/.bashrc", "if [ -f /etc/bashrc ]; then . /etc/bashrc; fi\n")
    for what, shell in [("at login", ("bash", "-l")), ("in a new terminal", ("bash",))]:
        s = enter(image, installed, shell=shell)
        check(f"installed, {what}", s.screen.text()[-2:], ["~", "❯"])
        check(f"installed, {what}: the system still sets the title of the window",
              "\x1b]0;" in s.raw, True)
        leave(s)
        with open(home + "/.bashrc", "a") as file:
            file.write("PS1='own> '\n")
        s = enter(image, installed, shell=shell)
        check(f"installed, {what}: a PS1 of one's own stays", s.screen.text()[-1].endswith("own>"), True)
        leave(s)
        write(home + "/.bashrc", "if [ -f /etc/bashrc ]; then . /etc/bashrc; fi\n")
    for name in ["dead_disk.py", "made_up_terminal.py", "container.sh"]:
        shutil.copy(here + "/tests/" + name, work + "/host/" + name)
    found = subprocess.run(["podman", "run", "--rm", "--privileged", "--network=none", "--pull=never", "--timeout=60",
                            "--name", f"mgem-prompt-{os.getpid()}", "--security-opt", "label=disable", "--volume",
                            f"{host}:/run/host:ro", "--env", "THROWAWAY_CONTAINER=1", "--env",
                            "PROGRAM=/run/host/usr/libexec/mgem-prompt", image, "python3", "/run/host/dead_disk.py"], capture_output=True, text=True, timeout=90)
    print(found.stdout + found.stderr, end="")
    made_up_terminal.failed += found.returncode != 0
    os.rename(host + "/usr/libexec/mgem-prompt", host + "/usr/libexec/away")
    s = enter(image)
    found = " ".join(s.screen.text())
    check("with nothing at /run/host there is no error",
          ["[toolbox]" in found, "error" in found.lower(), "No such" in found], [False, False, False])
    leave(s)

shutil.rmtree(work)
sys.exit(made_up_terminal.failed > 0)
