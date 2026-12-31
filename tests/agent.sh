#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Tests mgem-polkit-agent, as helpers/build.sh leaves it in dist/helpers, with the real polkit, its
# helper, fprintd with a reader that libfprint makes up, and pam_faillock. Run by "dev root", as
# the root of a container that is thrown away.
#   agent.sh            polkit's helper on its socket, as systemd has it
#   agent.sh program    the helper as a program that runs as root, where there is no socket
set -uo pipefail
[ -e /run/.containerenv ] || { echo "This is for the container: it changes accounts and PAM." >&2; exit 2; }
mkdir -p /run/dbus /run/polkit /run/faillock /run/systemd/sessions /run/user/1000 /tmp/prints
chown dev /run/user/1000
useradd eve; usermod -aG wheel eve; usermod -aG wheel dev; echo 'dev:open sesame' | chpasswd 2> /dev/null
cat > /etc/pam.d/system-auth <<'P'
auth required pam_env.so
auth required pam_faillock.so preauth silent
auth sufficient pam_fprintd.so
auth sufficient pam_unix.so nullok
auth required pam_faillock.so authfail
auth required pam_deny.so
account required pam_faillock.so
account required pam_unix.so
session optional pam_permit.so
P
# A container has no login, and polkit wants one.
printf 'UID=1000\nUSER=dev\nACTIVE=1\nSTATE=active\nREMOTE=0\nTYPE=wayland\nCLASS=user\n' > /run/systemd/sessions/1
cat > /tmp/login.c <<'C'
#include <string.h>
int sd_pid_get_session(int pid, char **name) { *name = strdup("1"); return 0; }
int sd_pidfd_get_session(int fd, char **name) { *name = strdup("1"); return 0; }
C
gcc -shared -fPIC -o /tmp/login.so /tmp/login.c || exit 2
# For a person at the computer polkit allows this by itself, but the made-up login is at none.
cat > /etc/polkit-1/rules.d/10-reader.rules <<'R'
polkit.addRule(function(action, subject) { if (action.id == "net.reactivated.fprint.device.verify") return "yes"; });
R
dbus-daemon --system --fork
LD_PRELOAD=/tmp/login.so /usr/lib/polkit-1/polkitd --no-debug > /tmp/polkitd.log 2>&1 &
FP_VIRTUAL_DEVICE=/tmp/reader STATE_DIRECTORY=/tmp/prints /usr/libexec/fprintd -t > /tmp/fprintd.log 2>&1 &
sleep 1.5
# As systemd's polkit-agent-helper.socket does it.
[ "${1:-}" = program ] || python3 -I - > /tmp/helper.log 2>&1 <<'P' &
import os, socket, subprocess
server = socket.socket(socket.AF_UNIX)
server.bind("/run/polkit/agent-helper.socket")
os.chmod("/run/polkit/agent-helper.socket", 0o666)
server.listen()
while True:
    client, _ = server.accept()
    subprocess.Popen(["/usr/lib/polkit-1/polkit-agent-helper-1", "--socket-activated"], stdin=client, stdout=client)
    client.close()
P
scan() {
    python3 -I -c 'import socket, sys
s = socket.socket(socket.AF_UNIX); s.connect("/tmp/reader"); s.sendall(sys.argv[1].encode()); s.shutdown(1)' "SCAN $1" 2> /dev/null
}
fprintd-enroll -f right-index-finger dev > /tmp/enrol.log 2>&1 &
for _ in 1 2 3 4 5 6; do sleep 0.7; scan a; done
# fprintd makes the reader's socket anew for root alone, so the touches come from here.
while :; do
    [ -e /tmp/touch ] && { scan "$(cat /tmp/touch)"; rm -f /tmp/touch; }
    sleep 0.1
done & touching=$!

cat > /tmp/drive.py <<'P'
import fcntl, json, os, queue, subprocess, sys, threading, time

failed = False
lines = queue.Queue()
# There is no logind to ask, so the login is told of as logind's own PAM module does.
agent = subprocess.Popen(["/mgem/dist/helpers/mgem-polkit-agent"], stdin=subprocess.PIPE,
                         stdout=subprocess.PIPE, text=True, env=os.environ | {"XDG_SESSION_ID": "1"})
threading.Thread(target=lambda: [lines.put(json.loads(line)) for line in agent.stdout], daemon=True).start()


def check(what, right):
    global failed
    print("PASS" if right else "FAIL", what, flush=True)
    failed = failed or not right


def until(test, seconds=6):
    """The first state for which test is true, or None."""
    end = time.time() + seconds
    while time.time() < end:
        try:
            state = lines.get(timeout=max(0.01, end - time.time()))
        except queue.Empty:
            break
        if test(state):
            return state
    return None


def tell(state, **what):
    agent.stdin.write(json.dumps({"id": state["id"]} | what) + "\n")
    agent.stdin.flush()


def scan(finger):
    with open("/tmp/new", "w") as file:
        file.write(finger)
    os.rename("/tmp/new", "/tmp/touch")
    while os.path.exists("/tmp/touch"):
        time.sleep(0.05)
    time.sleep(0.4)


def ask():
    # What was said about the request before is not about this one.
    time.sleep(0.3)
    while not lines.empty():
        lines.get()
    start = open("/proc/self/stat").read().rsplit(")", 1)[1].split()[19]
    return subprocess.Popen(["pkcheck", "--action-id", "org.freedesktop.policykit.exec", "--process",
                             f"{os.getpid()},{start},{os.getuid()}", "--allow-user-interaction"],
                            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def allowed(asked):
    try:
        return asked.wait(6) == 0
    except subprocess.TimeoutExpired:
        asked.kill()
        return None


def failures(who="dev"):
    return sum(line.rstrip().endswith("V") for line in
               subprocess.run(["faillock", "--user", who], capture_output=True, text=True).stdout.splitlines())


time.sleep(1.5)
for _ in range(2):
    asked = ask()
    check("the reader waits", until(lambda state: state.get("finger")) is not None)
    scan("a")
    check("a finger allows it", allowed(asked) is True)
time.sleep(1)
check("and leaves no wrong password behind", failures() == 0)

asked = ask()
state = until(lambda state: state.get("finger"))
tell(state, answer="wrong", question="")
state = until(lambda state: state.get("trouble") == "password" and not state["checking"])
check("after a wrong password the reader still waits", bool(state and state["finger"]))
tell(state, answer="open sesame", question="")
check("the password allows it while the reader waits", allowed(asked) is True)

# The check that was left has the reader until it is touched.
for _ in range(4):
    asked = ask()
    state = until(lambda state: state["id"])
    time.sleep(0.8)
    tell(state, refuse=True)
    answer = allowed(asked)
    check(f"a refusal refuses ({answer})", answer is False)
asked = ask()
state = until(lambda state: state["id"])
for _ in range(6):
    tell(state, person=1 - state["person"])
    state = until(lambda state: state["id"])
time.sleep(1.5)
check("refusing and changing the person count as no wrong password", failures("dev") + failures("eve") == 0)
tell(state, answer="open sesame", question="")
check("with the reader taken the password allows it", allowed(asked) is True)

asked = ask()
state = until(lambda state: state["id"])
scan("a")
state = until(lambda state: state.get("finger"))
check("a touch frees the reader again", state is not None)
tell(state, refuse=True)
allowed(asked)
asked = ask()
until(lambda state: state["id"])
scan("a")
time.sleep(0.5)
check("a finger for the refused one does not allow the next", asked.poll() is None)

state = until(lambda state: state.get("finger"))
tell({"id": 0}, dark=True)
check("no finger is waited for in the dark", until(lambda state: state.get("finger") is False) is not None)
scan("a")
check("and the one that lights the screens allows nothing", asked.poll() is None)
tell({"id": 0}, dark=False)
check("after that the reader waits again", until(lambda state: state.get("finger")) is not None)
guard = open("/run/user/1000/mgem-lock.guard", "w")
fcntl.flock(guard, fcntl.LOCK_EX)
scan("a")
check("a lock screen that starts refuses what is asked", allowed(asked) is False)
asked.kill()
agent.stdin.close()
check("the agent ends with its input", agent.wait(5) == 0)
sys.exit(failed)
P
runuser -u dev -- env XDG_RUNTIME_DIR=/run/user/1000 timeout 90 python3 -I /tmp/drive.py
code=$?
kill "$touching"
[ "$code" = 0 ] || tail -n 20 /tmp/polkitd.log /tmp/helper.log /tmp/fprintd.log /tmp/enrol.log
exit "$code"
