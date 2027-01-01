#!/usr/bin/python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Tries mgem-prompt and its Bash file in shells of their own, on a terminal that is made up. Every shell has a made-up
home and a made-up sudo. The program is built here to look for a container's files in a made-up folder, so that the
test can be in a container or not as it likes. It runs only in a container, with Go, as .project/tools/go/run does."""
import json
import os
import select
import re
import shutil
import subprocess
import sys
import tempfile
import time

sys.dont_write_bytecode = True
import made_up_terminal
from made_up_terminal import Screen, Terminal, check

if subprocess.run(["bash", os.path.join(os.path.dirname(os.path.abspath(__file__)), "container.sh")]).returncode:
    sys.exit(2)
here = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
work = tempfile.mkdtemp()
home, root = work + "/home", work + "/root"
os.makedirs(home + "/bin")
os.makedirs(root + "/etc/profile.d")
os.makedirs(root + "/usr/libexec")
script = root + "/etc/profile.d/zz-mgem-prompt.sh"
program = root + "/usr/libexec/mgem-prompt"
shutil.copy(here + "/helpers/cmd/mgem-prompt/mgem-prompt.sh", script)
run_folder = work + "/run"
os.makedirs(run_folder)
git = work + "/git"
os.symlink("/usr/bin/git", git)
building = dict(os.environ, CGO_ENABLED="0", GOCACHE=work + "/cache", XDG_CONFIG_HOME=work + "/go")
subprocess.run(["go", "build", "-ldflags", f"-X main.runFolder={run_folder} -X main.gitPath={git}", "-o", program,
                "./cmd/mgem-prompt"], cwd=here + "/helpers", env=building, check=True, timeout=300)
env = {"HOME": home, "PATH": home + "/bin:/usr/bin:/bin", "TERM": "xterm-256color", "LANG": "C.UTF-8",
       "GIT_CONFIG_SYSTEM": "/dev/null", "GIT_AUTHOR_NAME": "a", "GIT_AUTHOR_EMAIL": "a@b",
       "GIT_COMMITTER_NAME": "a", "GIT_COMMITTER_EMAIL": "a@b"}
SYSTEM = "PS1='[\\u@\\h \\W]\\$ '\n"
LOAD = f". {script}\n"
DEBIAN = ("PS1='${debian_chroot:+($debian_chroot)}\\[\\033[01;32m\\]\\u@\\h\\[\\033[00m\\]:"
          "\\[\\033[01;34m\\]\\w\\[\\033[00m\\]\\$ '\n")


def write(path, text, mode=0o644):
    with open(path, "w") as file:
        file.write(text)
    os.chmod(path, mode)


# Notes what it is asked. It works without a password between a command of its own and "sudo -k".
write(home + "/bin/sudo", '#!/bin/sh\nprintf "%s\\n" "$*" >> ~/asked\ncase "$1" in -k) rm -f ~/open;; '
      '-n) [ -e ~/open ];; *) touch ~/open;; esac\n', 0o755)


def sh(text):
    subprocess.run(["bash", "-ec", text], env=env, cwd=home, check=True, capture_output=True, timeout=60)


def settings(**chosen):
    os.makedirs(home + "/.config/mgem", exist_ok=True)
    write(home + "/.config/mgem/settings.json", json.dumps(chosen))


class Shell(Terminal):
    """An interactive Bash whose ~/.bashrc is what is given."""

    def __init__(self, rc=SYSTEM + LOAD, more={}, width=120):
        write(home + "/.bashrc", rc)
        super().__init__(["bash", "--noprofile", "-i"], dict(env, **more), home, width)


def ran(*names):
    return [name for name in names if os.path.exists(home + "/" + name)]


sh("""git config --global init.defaultBranch main
git init -q up; cd up; for f in a b c d; do echo $f > $f; done; git add .; git commit -qm one; cd ..
git clone -q up clean; git clone -q up messy; cd messy; echo x >> a; rm b; echo y >> c; git add c; git mv d e
echo n > new; git stash -q; git stash apply -q --index; cd ..
git clone -q up apart; cd apart; echo 1 > a; git commit -qam mine; cd ../up; echo 2 > a; git commit -qam theirs
cd ../apart; git fetch -q; git merge origin/main || true; cd ..
git clone -q up rebase; cd rebase; git reset -q --hard HEAD~1; echo 3 > a; git commit -qam mine
git rebase origin/main || true; cd ..
mkdir -p one/two/three/four; git init -q five; mkdir "$(printf 'odd\\033[31m')" """)

s = Shell()
check("at home", s.screen.text()[-2:], ["~", "❯"])
check("a long path", s.run("cd ~/one/two/three/four"), ["…/two/three/four", "❯"])
check("three folders are whole", s.run("cd ~/one/two/three"), ["~/one/two/three", "❯"])
check("the top", s.run("cd /"), ["/ [read-only]", "❯"])
check("a folder that cannot be written in", s.run("cd /usr/share"), ["/usr/share [read-only]", "❯"])
s.run("cd ~/clean; git fetch -q")
check("one behind", s.run("true"), ["…/clean on Y main:origin-main [<1]", "❯"])
s.run("git merge -q")
check("in step", s.run("true"), ["…/clean on Y main:origin-main [=]", "❯"])
check("all signs", s.run("cd ~/messy"), ["…/messy on Y main:origin-main [-1 ~1 *1 +1 %1 $1 =]", "❯"])
check("a merge with a conflict", s.run("cd ~/apart"), ["…/apart on Y main:origin-main [!1 >1 <1] (MERGING)", "❯"])
found = s.run("cd ~/rebase")
check("a rebase under way", "(REBASING 1 of 1)" in found[0], True)
check("no branch", re.sub("[0-9a-f]{7}", "HASH", found[0]).split(" [")[0], "…/rebase on Y HEAD (HASH)")
check("an empty repository", s.run("cd ~/five"), ["…/five on Y main", "❯"])
check("a colour in a name", s.run("cd ~/odd*"), ["~/odd?[31m", "❯"])
os.mkdir(home + "/$(touch ${HOME}ran1)`touch ~\\ran2`")
os.mkdir(home + "/\\u\\$(x)\u202eabc")
check("a command in a name", s.run("cd ~/\\$\\(*"), ["~/$(touch ${HOME}ran1)`touch ~\\ran2`", "❯"])
check("a prompt's own codes and a turned text in a name", s.run("cd ~/\\\\u*"), ["~/\\u\\$(x)?abc", "❯"])
check("nothing in a name is run", ran("ran1", "ran2"), [])
os.mkdir(home + "/gone")
s.run("cd ~/gone")
check("a folder that is gone", s.run("rmdir ~/gone"), ["~/gone [read-only]", "❯"])
s.run("cd")
s.run("false")
check("a failure is red", "\x1b[1;31m❯" in s.raw, True)
s.run("true")
check("and green after", "\x1b[1;32m❯" in s.raw, True)
asked = lambda: open(home + "/asked").read().count("\n") if os.path.exists(home + "/asked") else 0
check("no sudo, no question", asked(), 0)
check("after sudo", s.run("sudo ls")[-3:], ["sudo privileges", "~", "❯"])
check("asked without running anything or making sudo remember longer", open(home + "/asked").read(),
      "ls\n-n -N -v\n")
check("still there, and not asked again at once", [s.run("true"), asked()], [["sudo privileges", "~", "❯"], 2])
# As if the answer were from long ago.
check("asked again after a while", [s.run("_mgem_prompt_state=1"), asked()], [["sudo privileges", "~", "❯"], 3])
os.remove(home + "/open")
check("it goes when sudo forgets", [s.run("_mgem_prompt_state=1"), asked()], [["~", "❯"], 4])
check("and then nothing is asked", [s.run("true"), s.run(""), asked()], [["~", "❯"], ["~", "❯"], 4])
s.run("sudo ls")
check("sudo -k ends it", s.run("sudo -k"), ["~", "❯"])
before = asked()
s.run("")
check("and asks nothing", asked(), before)
check("sudo that wants a password", s.run("echo sudo"), ["sudo", "~", "❯"])
# The history does not take a command again that it has already, which can be the one that opens sudo.
for control, between in ("ignoreboth", " true"), ("ignorespace:erasedups", "true"):
    s.run(f"HISTCONTROL={control}")
    s.run("sudo ls")
    s.run(between)
    os.remove(home + "/open")
    # As if the answer were from long ago, by a line that is not kept.
    check(f"no tag before, {control}", s.run(" _mgem_prompt_state=1"), ["~", "❯"])
    check(f"sudo typed again, {control}", s.run("sudo ls")[-3:], ["sudo privileges", "~", "❯"])
s.run("sudo -k")
s.run("HISTCONTROL=")
s.run("echo sudo")
before = asked()
s.run("")
check("Enter alone does not ask", asked(), before)
s.run("HISTSIZE=3")
for n in range(4):
    s.run(f"echo {n}")
before = asked()
s.run("echo sudo again")
check("also when the history is full", asked(), before + 1)
s.run("HISTSIZE=500")

check("a quick command is not timed", "took" in " ".join(s.run("sleep 0.5")), False)
check("a slow one is", s.run("sleep 2.1", quiet=2.5), ["~ took 2s", "❯"])
check("and only that once", s.run(""), ["~", "❯"])

# What the settings say holds from the next Enter on.
s.run("sudo ls")
settings(promptSudo=False)
check("no tag for sudo", s.run("true"), ["~", "❯"])
settings(promptFolders=1, promptLines=1)
check("one line and one folder", s.run("cd ~/one/two"), ["sudo privileges  …/two ❯"])
settings(promptCounts=False)
check("no counts", s.run("cd ~/messy")[-2:], ["…/messy on Y main", "❯"])
settings(promptGit=False)
check("no git", s.run("true")[-2:], ["…/messy", "❯"])
settings(promptTime=False)
check("no time", "took" in " ".join(s.run("sleep 2.1", quiet=2.5)), False)
write(home + "/.config/mgem/settings.json", "{broken")
check("a damaged file gives the usual prompt", s.run("cd")[-2:], ["~", "❯"])
settings(prompt=False)
found = s.run("true")
check("switched off, the system's prompt is back", bool(re.fullmatch(r"\[.+@.+ ~\]\$", found[-1])), True)
check("as PS1 says", s.run("printf '%s\\n' \"$PS1\"")[0], "[\\u@\\h \\W]\\$")
settings()
check("and on again at the next Enter", s.run("true")[-2:], ["~", "❯"])
s.close()
os.remove(home + "/.config/mgem/settings.json")

r = Shell(more={"SSH_CONNECTION": "1 2 3 4"})
name = os.uname().nodename.split(".")[0]
check("another computer", [line for line in r.screen.text() if "shell on" in line], [f"remote shell on {name}"])
os.remove(home + "/asked")
r.close()

# A container, by the files that Podman and Toolbox make.
write(run_folder + "/.containerenv", 'engine="podman"\nname="box"\n')
for kind, mark, more in [("container", None, {}), ("distrobox", None, {"CONTAINER_ID": "box"}),
                         ("toolbox", ".toolboxenv", {})]:
    if mark:
        write(f"{run_folder}/{mark}", "")
    os.path.exists(home + "/asked") and os.remove(home + "/asked")
    c = Shell(more=more)
    check(f"a {kind} is told", c.screen.text()[-3:], [f"box [{kind}]", "~", "❯"])
    check("and sudo is not asked there", [c.run("sudo ls")[-3:], open(home + "/asked").read()],
          [[f"box [{kind}]", "~", "❯"], "ls\n"])
    settings(promptContainer=False)
    check("the tag can be left out", c.run("true"), ["~", "❯"])
    check("and sudo is still not asked", [c.run("sudo ls"), open(home + "/asked").read()], [["~", "❯"], "ls\nls\n"])
    os.remove(home + "/.config/mgem/settings.json")
    c.close()
write(run_folder + "/.containerenv", "")
os.remove(run_folder + "/.toolboxenv")
c = Shell()
check("a container without a name goes by the host's", c.screen.text()[-3], os.uname().nodename.split(".")[0] + " [container]")
c.close()
os.remove(run_folder + "/.containerenv")
os.remove(home + "/asked")

# What it leaves alone.
mine = Shell(SYSTEM + LOAD + "PS1='mine> '\n")
check("a PS1 of one's own stays", mine.screen.text()[-1], "mine>")
check("at every prompt", mine.run("true"), ["mine>"])
check("and the hook goes", mine.run("echo ${PROMPT_COMMAND[*]}-$PS0.")[0].count("_mgem"), 0)
mine.close()
before = Shell("PS1='early> '\n" + LOAD)
check("one set before the file was loaded", before.run("true"), ["early>"])
before.close()
for what, rc in [
    ("a PROMPT_COMMAND that sets PS1, added after", "PROMPT_COMMAND+=(theirs)\n"),
    ("one put in the place of the first", "PROMPT_COMMAND=theirs\n"),
    ("one put before", 'PROMPT_COMMAND=(theirs "${PROMPT_COMMAND[@]}")\n'),
    ("one that is one text with what was there", 'PROMPT_COMMAND="theirs;${PROMPT_COMMAND-}"\n'),
]:
    t = Shell(SYSTEM + LOAD + "theirs() { saw=$?; PS1='theirs> '; }\n" + rc)
    check(what, [t.run("true"), t.run("false"), t.run("echo $saw")], [["theirs>"], ["theirs>"], ["1", "theirs>"]])
    t.close()
h = Shell(SYSTEM + LOAD + "PROMPT_COMMAND+=('seen=$?')\nPROMPT_COMMAND=\"first=\\$?\"\n")
check("a PROMPT_COMMAND that leaves PS1 alone", h.run("(exit 7)"), ["~", "❯"])
check("sees how the last command went, before and after", h.run("echo $first $seen")[0], "7 7")
check("$? is the command's", [h.run("(exit 3)"), h.run("echo $?")[0]][1], "3")
h.run("trap 'seen_debug=$BASH_COMMAND' DEBUG")
check("a DEBUG trap stays and works", h.run("trap -p DEBUG")[0], "trap -- 'seen_debug=$BASH_COMMAND' DEBUG")
h.run("trap - DEBUG")
check("PS1 is changed by hand", [h.run("PS1='x> '"), h.run("true")], [["x>"], ["x>"]])
h.close()
v = Shell(SYSTEM + LOAD)
v.run('PS1="(env) $PS1"')
check("something put before PS1 keeps the prompt up to date", v.run("cd ~/one"), ["(env)", "~/one", "❯"])
v.run('PS1=${PS1#"(env) "}')
check("and can be taken away", v.run("cd"), ["~", "❯"])
check("PS1 does not come down to a shell below", v.run("bash --norc -c 'echo [$PS1]'")[0], "[]")
v.close()
marks = "PS1='\\[\\e]133;D;$?\\e\\\\\\e]133;A\\e\\\\\\]'\"[\\u@\\h \\W]\\\\$ \"'\\[\\e]133;B\\e\\\\\\]'\n"
m = Shell(marks + LOAD)
check("what the terminal puts around the prompt stays", [m.screen.text()[-2:], "\x1b]133;A" in m.raw,
      "\x1b]133;B" in m.raw], [["~", "❯"], True, True])
m.close()
for what, system in [
    ("Fedora's coloured prompt", "PS1='${PROMPT_START@P}\\[\\e[0m\\]x\\$${PROMPT_END:+\\[\\e[0m\\]} '\n"),
    ("Toolbox's", "PS1='\\[\\e[35m\\]⬢ \\[\\e[0m\\][\\u@\\h \\W]\\$ '\n"),
    ("Distrobox's", "PS1='📦[\\u@box \\W]\\$ '\n"),
    ("Debian's", "PS1='${debian_chroot:+($debian_chroot)}\\u@\\h:\\w\\$ '\n"),
    ("the coloured one of Debian's ~/.bashrc", DEBIAN),
    ("the one of Raspberry Pi OS", DEBIAN.replace("\\[\\033[00m\\]\\$ '", " \\$\\[\\033[00m\\] '")),
    ("Debian's with the title of the window", DEBIAN + 'PS1="\\[\\e]0;${debian_chroot:+($debian_chroot)}\\u@\\h: \\w\\a\\]$PS1"\n'),
]:
    d = Shell(system + LOAD)
    check(what + " makes way", d.screen.text()[-2:], ["~", "❯"])
    d.close()
for what, more, rc in [
    ("a terminal without colours", {"TERM": "dumb"}, SYSTEM + LOAD),
    ("a shell in the manner of sh", {}, SYSTEM + "set -o posix\n" + LOAD),
    ("Debian's in a chroot with a name", {}, "debian_chroot=jail\n" + DEBIAN + LOAD),
]:
    d = Shell(rc, more)
    check(what + " keeps the system's", d.screen.text()[-1].endswith("$"), True)
    d.close()
twice = Shell(SYSTEM + LOAD + LOAD)
check("loaded twice", [twice.screen.text()[-2:], twice.run("echo ${PROMPT_COMMAND[*]}")[0].count("_mgem")],
      [["~", "❯"], 1])
twice.close()
for what, rc in [
    ("a PS1 that cannot be changed", SYSTEM + LOAD + "readonly PS1\n"),
    ("one before the file is loaded", SYSTEM + "readonly PS1\n" + LOAD),
    ("a PS0 that cannot be changed", SYSTEM + "readonly PS0=\n" + LOAD),
    ("a PROMPT_COMMAND that cannot be changed", SYSTEM + "readonly PROMPT_COMMAND=true\n" + LOAD),
]:
    d = Shell(rc)
    found = d.run("true") + d.run("true")
    check(what + " keeps the system's prompt, without an error",
          [len(found), all(line.endswith("~]$") for line in found)], [2, True])
    d.close()
strict = Shell(SYSTEM + "set -euo pipefail\n" + LOAD)
check("a shell that ends at errors and unset names", [strict.run("cd ~/messy")[-1], strict.run("sudo ls")[-1],
      strict.run("sleep 0")[-1], strict.run("echo alive")[0]], ["❯", "❯", "❯", "alive"])
strict.close()
os.remove(home + "/asked")

# Without the program, and when it goes away, there is no error.
os.rename(program, program + ".away")
d = Shell()
check("no program, no error", d.screen.text()[-1].endswith("~]$"), True)
check("and nothing hooked", d.run("echo ${PROMPT_COMMAND[*]-}.")[0].count("_mgem"), 0)
d.close()
os.rename(program + ".away", program)
d = Shell()
os.rename(program, program + ".away")
found = d.run("true")
check("a program that goes away leaves the system's prompt, without an error",
      [len(found), found[0].endswith("~]$")], [1, True])
os.rename(program + ".away", program)
check("and it comes back", d.run("true"), ["~", "❯"])
d.close()

# Readline knows how wide the prompt is: a long line that is edited stands where it should.
for lines in (2, 1):
    settings(promptLines=lines)
    w = Shell(width=30)
    w.run("cd ~/clean")
    w.screen = Screen(30)
    w.keys("\x0c")
    typed = "echo " + "abcdefghij" * 7
    w.keys(typed)
    w.keys("\x01")
    w.keys("\x1bf")
    w.keys(" X")
    w.keys("\x05")
    w.keys("Z")
    shown = "".join(w.screen.text())
    wanted = "echo X " + "abcdefghij" * 7 + "Z"
    check(f"a long line edited, with a prompt of {lines}", shown[shown.index("❯") + 2:], wanted)
    w.screen = Screen(30)
    w.keys("\x0c")
    shown = "".join(w.screen.text())
    check("and drawn anew", shown[shown.index("❯") + 2:], wanted)
    w.close()
os.remove(home + "/.config/mgem/settings.json")

# Git that takes too long.
write(work + "/slow.go", 'package main\nimport "time"\nfunc main() { time.Sleep(20 * time.Second) }\n')
os.remove(git)
subprocess.run(["go", "build", "-o", git, work + "/slow.go"], cwd=work, env=building, check=True, timeout=300)
g = Shell()
g.run("cd ~/clean", quiet=1)
start = time.time()
os.write(g.fd, b"true\n")
seen = b""
while b"\xe2\x9d\xaf" not in seen and time.time() < start + 5:
    if select.select([g.fd], [], [], 0.05)[0]:
        seen += os.read(g.fd, 65536)
took = time.time() - start
check("a slow git is given 0.6 s", [0.55 < took < 1.2, "..." in seen.decode()], [True, True])
g.read()
left = subprocess.run(["ps", "-eo", "args"], capture_output=True, text=True).stdout if shutil.which("ps") else \
    " ".join(open(f"/proc/{p}/cmdline").read() for p in os.listdir("/proc") if p.isdigit() and
             os.path.exists(f"/proc/{p}/cmdline"))
check("and is not left running", git + " " in left.replace("\0", " "), False)
g.close()

shutil.rmtree(work)
sys.exit(made_up_terminal.failed > 0)
