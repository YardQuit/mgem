#!/usr/bin/python3 -I
# SPDX-License-Identifier: GPL-3.0-or-later
"""Talks to mgem-put-key as the window does: put_key_talk.py PROGRAM ASKPASS JOB ANSWER...

Prints the states that it comes to. After each it gives the next ANSWER, such as "same", and closes the input when there
is none left. An answer that begins with a number is sent as it stands, "sleep:N" waits, "run:COMMAND" runs something
first, "?ANSWER" is one that is to change nothing: the input is closed two seconds later. "close:N" closes it after N
seconds without waiting for a state. All that was told goes to the file
"told" in the home folder."""
import json
import os
import subprocess
import sys
import time

program, askpass, job, *answers = sys.argv[1:]
with subprocess.Popen([program, askpass], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True, bufsize=1) as put:
    put.stdin.write(json.dumps(json.loads(job)) + "\n")
    if answers and answers[0].startswith("close:"):
        time.sleep(float(answers[0][6:]))
        begun = time.monotonic()
        put.stdin.close()
        put.wait()
        print("ended" if time.monotonic() - begun < 4 else "late")
        sys.exit()
    states = []
    with open(os.path.expanduser("~/told"), "w", encoding="utf-8") as told:
        for line in put.stdout:
            told.write(line)
            told.flush()
            said = json.loads(line)
            if "turn" not in said or not said["turn"]:
                # How far it is, which is not waited with.
                continue
            states.append(said["state"])
            while answers and answers[0].startswith(("sleep:", "run:")):
                what, _, rest = answers.pop(0).partition(":")
                if what == "sleep":
                    time.sleep(float(rest))
                else:
                    subprocess.run(["bash", "-c", rest], check=False)
            if said["state"] in ("there", "done"):
                continue
            if not answers:
                put.stdin.close()
                break
            while answers and answers[0][0].isdigit():
                put.stdin.write(answers.pop(0) + "\n")
                time.sleep(0.5)
            if answers and answers[0].startswith("?"):
                put.stdin.write(f"{said['turn']} {answers.pop(0)[1:]}\n")
                time.sleep(2)
                put.stdin.close()
                continue
            if answers:
                put.stdin.write(f"{said['turn']} {answers.pop(0)}\n")
    print(*states)
