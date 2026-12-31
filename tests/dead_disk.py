#!/usr/bin/python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Tries mgem-prompt on a disk that never answers: a FUSE file system that nothing serves. It mounts one, so it runs
only as root in a container that is thrown away, as tests/bash_prompt_containers.py starts it, with the program in
PROGRAM."""
import ctypes
import os
import signal
import subprocess
import sys
import tempfile
import time

sys.dont_write_bytecode = True
import made_up_terminal
from made_up_terminal import check

if subprocess.run(["bash", os.path.join(os.path.dirname(os.path.abspath(__file__)), "container.sh")]).returncode:
    sys.exit(2)
program = os.environ["PROGRAM"]
work = tempfile.mkdtemp()
dead, home, repo = work + "/dead", work + "/home", work + "/home/repo"
os.makedirs(dead)
os.makedirs(repo)
with open(repo + "/.git", "w") as file:
    file.write(f"gitdir: {dead}/x\n")
fuse = os.open("/dev/fuse", os.O_RDWR)
libc = ctypes.CDLL(None, use_errno=True)
options = f"fd={fuse},rootmode=40000,user_id=0,group_id=0".encode()
if libc.mount(b"dead", dead.encode(), b"fuse", 0, options):
    sys.exit("no FUSE here: " + os.strerror(ctypes.get_errno()))


def prompt(folder, state="0", config=home + "/.config"):
    """Runs the program as Bash does, with PWD in the folder. Returns the lines it prints and the seconds it took."""
    env = {"HOME": home, "XDG_CONFIG_HOME": config, "PATH": "/usr/bin", "PWD": folder}
    start = time.time()
    try:
        out = subprocess.run([program, "prompt", "0", "", state], env=env, cwd=work, stdin=subprocess.DEVNULL,
                             capture_output=True, text=True, timeout=8).stdout
    except subprocess.TimeoutExpired:
        out = ""
    return out.split("\n", 1) if "\n" in out else ["0", out], time.time() - start


for what, folder, config in [("a repository whose git folder is there", repo, home + "/.config"),
                             ("a folder there", dead + "/a", home + "/.config"),
                             ("settings there", home, dead)]:
    (state, shown), took = prompt(folder, config=config)
    check(f"{what}: the prompt still comes, within 2 s", ["❯" in shown, took < 2.2], [True, True])
    if folder != home:
        (_, shown), took = prompt(folder, state, config)
        check(f"{what}: and the next is not slow again", ["❯" in shown, took < 0.5], [True, True])

running = subprocess.Popen([program, "prompt", "0", "", "0"], env={"HOME": home, "PWD": repo}, cwd=work,
                           stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, start_new_session=True)
time.sleep(0.4)
start = time.time()
os.killpg(running.pid, signal.SIGINT)
try:
    status = running.wait(timeout=5)
except subprocess.TimeoutExpired:
    status = "still there"
check("C-c ends it at once", [status, time.time() - start < 0.3], [-signal.SIGINT, True])
# Whatever still waits for the disk is let go.
os.close(fuse)
sys.exit(made_up_terminal.failed > 0)
