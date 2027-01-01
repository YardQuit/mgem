#!/usr/bin/python3 -I
# SPDX-License-Identifier: GPL-3.0-or-later
"""Tests that an administrator's password is good for one change alone, with the real polkit, timedated, NetworkManager
and mgem-polkit-agent, by "dev network". The helpers are those in dist/helpers.
    one_change.py calls    mgem-change: what it asks for, and who can get at it
    one_change.py vpn      vpn.py, while another program of the person writes to it"""
import json
import os
import signal
import subprocess
import sys
import threading
import time

if subprocess.run(["bash", os.path.join(os.path.dirname(os.path.abspath(__file__)), "container.sh")]).returncode:
    sys.exit(2)

CHANGE, AGENT = "/usr/libexec/mgem-change", "/usr/libexec/mgem-polkit-agent"
VPN = "/mgem/qml/Mgem/Vpn/vpn.py"
PASSWORD = "open sesame"
failed = False


def check(what, found, expected):
    global failed
    if found == expected:
        print("PASS", what, flush=True)
    else:
        failed = True
        print(f"FAIL {what}: {found!r}, not {expected!r}", flush=True)


def until(true, patience=15):
    """Waits until something is so, and returns whether it is."""
    end = time.monotonic() + patience
    while not true():
        if time.monotonic() > end:
            return False
        time.sleep(0.05)
    return True


def prepare(part):
    """Lays out the container as root, and runs the part as the person, in a login of theirs."""
    for path in (CHANGE, AGENT):
        built = f"/mgem/dist/helpers/{os.path.basename(path)}"
        if os.path.exists(built):
            # As the package has them.
            subprocess.run(["install", "-m", "0711", built, path], check=True)
    subprocess.run(["usermod", "-aG", "wheel", "dev"], check=True)
    subprocess.run(["chpasswd"], input=f"dev:{PASSWORD}", text=True, check=True)
    if part == "vpn":
        for name, address in (("one", "10.9.0.2/24"), ("two", "10.9.1.2/24")):
            key = subprocess.run(["wg", "genkey"], capture_output=True, text=True, check=True).stdout.strip()
            subprocess.run(["nmcli", "connection", "add", "type", "wireguard", "ifname", name, "con-name", name,
                            "autoconnect", "no", "ipv4.method", "manual", "ipv4.addresses", address,
                            "wireguard.private-key", key], check=True, stdout=subprocess.DEVNULL)
    sys.exit(subprocess.run(["systemd-run", "--quiet", "--pipe", "--wait", "--setenv=THROWAWAY_CONTAINER",
                             "-p", "User=dev", "-p", "PAMName=made-up-login", __file__, part]).returncode)


class Lines:
    """A program whose lines of JSON are kept as they come."""

    def __init__(self, command, **more):
        self.process = subprocess.Popen(command, stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True, **more)
        self.said = []
        threading.Thread(target=self.listen, daemon=True).start()

    def listen(self):
        for line in self.process.stdout:
            self.said.append(json.loads(line))

    def tell(self, **what):
        self.process.stdin.write(json.dumps(what) + "\n")
        self.process.stdin.flush()


class Agent(Lines):
    """The program that asks the person for the password."""

    def __init__(self):
        super().__init__([AGENT])
        self.seen = 0
        time.sleep(1)

    def now(self):
        return self.said[-1] if self.said else {"id": 0}

    def count(self):
        """How many questions there were since the last time."""
        ids = {one["id"] for one in self.said} - {0}
        new, self.seen = len(ids) - self.seen, len(ids)
        return new

    def asked(self, patience=15):
        """Waits for a question that can be answered."""
        return until(lambda: self.now()["id"] and not self.now()["checking"], patience)

    def answer(self, text=PASSWORD):
        """Types something for the question there is, and waits for it to go."""
        if not self.asked():
            return
        now = self.now()
        self.tell(id=now["id"], question=now["question"], answer=text)
        until(lambda: self.now()["id"] != now["id"] or self.now()["trouble"])

    def refuse(self):
        if self.asked():
            now = self.now()
            self.tell(id=now["id"], refuse=True)
            until(lambda: self.now()["id"] != now["id"])


def zone(name):
    """The call that gives the computer a time zone."""
    return {"service": "org.freedesktop.timedate1", "path": "/org/freedesktop/timedate1",
            "interface": "org.freedesktop.timedate1", "method": "SetTimezone", "signature": "sb",
            "arguments": [name, True], "limit": 60}


def zone_now():
    return os.path.realpath("/etc/localtime").removeprefix("/usr/share/zoneinfo/")


def change(*calls, window=os.getpid()):
    return subprocess.Popen([CHANGE], env={"MGEM_CALLS": json.dumps(calls), "MGEM_WINDOW": str(window)},
                            stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)


def answers(process):
    out, _ = process.communicate(timeout=70)
    return ["done" if "result" in json.loads(line) else "no" for line in out.splitlines()]


def ways_in(pid):
    """Opens the input, the output and the environment of a process of the same person, and returns which of them could
    be opened. Only from the moment that its program is executed is the process closed, and Popen returns after that, so
    this says nothing of the time before. A debugger is not tried."""
    found = []
    for name, mode in (("fd/0", os.O_WRONLY), ("fd/1", os.O_WRONLY), ("environ", os.O_RDONLY)):
        try:
            descriptor = os.open(f"/proc/{pid}/{name}", mode)
        except OSError:
            continue
        os.close(descriptor)
        found.append(name)
    return found


def calls():
    agent = Agent()
    other = subprocess.Popen(["sleep", "60"], stdin=subprocess.PIPE, stdout=subprocess.PIPE)
    time.sleep(0.2)
    check("another process of the person can be got at", ways_in(other.pid), ["fd/0", "fd/1", "environ"])
    other.kill()
    at_once = []
    for _ in range(50):
        one = change(zone("Asia/Tokyo"))
        at_once += ways_in(one.pid)
        one.kill()
        one.wait()
        one.stdin.close()
        one.stdout.close()
    check("one that makes a change cannot, from when its program is executed", at_once, [])
    until(lambda: not agent.now()["id"], 5)
    agent.count()

    one = change(zone("Asia/Tokyo"))
    agent.asked()
    check("the change waits for the password", (agent.count(), zone_now() == "Asia/Tokyo"), (1, False))
    check("nor while it is asked for", ways_in(one.pid), [])
    agent.answer()
    check("and is made with it", (answers(one), zone_now()), (["done"], "Asia/Tokyo"))
    one = change(zone("Europe/Oslo"))
    check("the next one asks again", (agent.asked(), agent.count(), zone_now()), (True, 1, "Asia/Tokyo"))
    agent.refuse()
    check("and is not made when that is refused", (answers(one), zone_now()), (["no"], "Asia/Tokyo"))

    one = change(zone("Europe/Oslo"), zone("Europe/Rome"), zone("Europe/Paris"))
    agent.answer()
    check("several in one change ask once", (answers(one), agent.count(), zone_now()),
          (["done"] * 3, 1, "Europe/Paris"))
    one = change(zone("Europe/Oslo"), zone("No/Where"), zone("Europe/Rome"))
    agent.answer()
    check("what comes after one that fails is not made", (answers(one), agent.count(), zone_now()),
          (["done", "no"], 1, "Europe/Oslo"))
    one = change(zone("Europe/Rome"), zone("Europe/Paris"))
    agent.refuse()
    check("nor after a refusal", (answers(one), agent.count(), zone_now()), (["no"], 1, "Europe/Oslo"))

    first, second = change(zone("Europe/Rome")), change(zone("Europe/Paris"))
    agent.answer()
    agent.answer()
    check("two at once are asked about one by one", (answers(first), answers(second), agent.count()),
          (["done"], ["done"], 2))

    before = zone_now()
    window = subprocess.Popen(["python3", "-I", "-c",
                               "import os, subprocess; os.environ['MGEM_WINDOW'] = str(os.getpid()); "
                               f"print(subprocess.Popen(['{CHANGE}']).pid, flush=True); input()"],
                              env={"MGEM_CALLS": json.dumps([zone("Asia/Tokyo")])},
                              stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)
    pid = int(window.stdout.readline())
    agent.asked()
    window.send_signal(signal.SIGKILL)
    window.wait()
    gone = until(lambda: not os.path.exists(f"/proc/{pid}") or " Z " in open(f"/proc/{pid}/stat").read(), 5)
    check("it ends with the window that started it", gone, True)
    check("the question goes too, and nothing is changed",
          (until(lambda: not agent.now()["id"], 5), zone_now()), (True, before))
    agent.count()
    check("one whose window is gone already asks nothing",
          (answers(change(zone("Asia/Tokyo"), window=1)), agent.count()), (["no"], 0))
    agent.process.stdin.close()


def vpn():
    agent = Agent()
    helper = Lines(["/usr/bin/python3", "-I", VPN])
    state = lambda: next((one["state"] for one in reversed(helper.said) if "state" in one), {"vpns": []})
    known = lambda: {one["name"]: one for one in state()["vpns"]}
    reply = lambda number: next((one for one in helper.said if one.get("id") == number), None)
    until(lambda: len(known()) == 2)
    one, two = known()["one"]["uuid"], known()["two"]["uuid"]
    helper.tell(id=1, do="change", uuid=one, autoconnect=True)
    agent.answer()
    until(lambda: reply(1))
    until(lambda: known()["one"]["autoconnect"], 3)
    check("a VPN of the whole computer is changed with a password",
          (reply(1), agent.count(), known()["one"]["autoconnect"]), ({"id": 1}, 1, True))
    # Through this end of its input, as another program finds it with whoever started the window.
    with open(f"/proc/{os.getpid()}/fd/{helper.process.stdin.fileno()}", "w") as theirs:
        theirs.write(json.dumps({"id": 2, "do": "remove", "uuid": two}) + "\n")
    until(lambda: reply(2), 3)
    check("what another program writes then does nothing by itself", (reply(2), sorted(known())),
          (None, ["one", "two"]))
    check("but is asked about", (agent.asked(), agent.count()), (True, 1))
    agent.refuse()
    until(lambda: reply(2))
    check("and not done when that is refused", (reply(2), sorted(known())),
          ({"id": 2, "problem": "denied"}, ["one", "two"]))
    helper.tell(id=3, do="public", uuid=one)
    agent.answer()
    until(lambda: reply(3))
    check("its public key is had with a password", (len((reply(3) or {}).get("text", "")), agent.count()), (44, 1))
    helper.tell(id=4, do="public", uuid=two)
    check("which is asked for each time", (agent.asked(), agent.count()), (True, 1))
    agent.refuse()
    check("the helper itself cannot be got at", ways_in(helper.process.pid), [])
    helper.tell(id=5, do="remove", uuid=two)
    agent.answer()
    until(lambda: reply(5) and len(known()) == 1)
    check("a VPN is removed with a password", (reply(5), sorted(known())), ({"id": 5}, ["one"]))
    agent.process.stdin.close()
    helper.process.stdin.close()


if os.getuid() == 0:
    prepare(sys.argv[1])
{"calls": calls, "vpn": vpn}[sys.argv[1]]()
sys.exit(failed)
