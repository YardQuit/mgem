# SPDX-License-Identifier: GPL-3.0-or-later
"""Runs a command and prints how each process under it is closed in: closed_in.py COMMAND..."""
import os
import subprocess
import sys
import time

KINDS = "net", "mnt", "user", "pid"


def spaces(process):
    return [os.readlink(f"/proc/{process}/ns/{kind}") for kind in KINDS]


def below(process):
    """Returns the processes under a process."""
    try:
        found = [int(child) for task in os.listdir(f"/proc/{process}/task")
                 for child in open(f"/proc/{process}/task/{task}/children").read().split()]
    except OSError:
        return []
    return found + [further for child in found for further in below(child)]


ours = spaces("self")
run = subprocess.Popen(sys.argv[1:], stdout=subprocess.DEVNULL)
seen = {}
while run.poll() is None:
    for process in below(run.pid):
        try:
            name = os.path.basename(open(f"/proc/{process}/cmdline").read().split("\0")[0])
            own = [f"{kind}={'ours' if a == b else 'own'}" for kind, a, b in zip(KINDS, spaces(process), ours)]
            filtered = "Seccomp:\t2" in open(f"/proc/{process}/status").read()
            limits = open(f"/proc/{process}/limits").read()
            most = limits.split("Max address space")[1].split()[0]
            home = os.path.exists(f"/proc/{process}/root{os.path.expanduser('~')}")
        except OSError:
            continue
        # One that is ending has let go of some of it already.
        if name and os.path.exists(f"/proc/{process}/root/usr"):
            seen[process, name] = f"{name} {' '.join(own)} seccomp={'yes' if filtered else 'no'} home={'seen' if home else 'hidden'} memory={most}"
    time.sleep(0.002)
print(*seen.values(), sep="\n")
sys.exit(run.returncode)
