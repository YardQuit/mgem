#!/usr/bin/python3 -I
# SPDX-License-Identifier: GPL-3.0-or-later
"""Takes the place of vpn.py in the test of its window, with VPNs that do not exist. It writes what it is asked to the
file "told" in the folder that MADE_UP names, and what is asked for with a password only whether that was right. What is
in the file "now" there it says by itself."""
import json
import os
import sys
import threading
import time

STATE = os.environ["MADE_UP"]
USUAL = {"kind": "wireguard", "state": "down", "foreign": False, "autoconnect": False, "everything": True,
         "carries": [True, True], "stops": [True, True], "dns": True, "apart": False, "named": False, "inside": True,
         "login": False, "keep": False, "username": None, "silent": False}
vpns = [{**USUAL, "uuid": "a", "name": "Attic", "carries": [True, False], "dns": False, "named": True},
        {**USUAL, "uuid": "o", "name": "Office", "kind": "openvpn", "login": True, "username": "",
         "carries": [None, None], "dns": None},
        {**USUAL, "uuid": "w", "name": "wg0\u202e", "foreign": True, "state": "up", "addresses": ["198.51.100.7"]}]


def say(**what):
    print(json.dumps(what), flush=True)


def tell():
    say(state={"vpns": vpns, "openvpn": True, "running": True, "tailscale": "beside"})


def find(uuid):
    return next(vpn for vpn in vpns if vpn["uuid"] == uuid)


def by_itself():
    while True:
        time.sleep(0.1)
        if os.path.exists(f"{STATE}/now"):
            os.rename(f"{STATE}/now", f"{STATE}/then")
            with open(f"{STATE}/then") as file:
                print(file.read(), end="", flush=True)


threading.Thread(target=by_itself, daemon=True).start()
tell()
for line in sys.stdin:
    asked = json.loads(line)
    number, what = asked.pop("id"), asked.pop("do")
    result = {}
    if what == "answer":
        asked["text"] = {"open sesame": "right", None: None}.get(asked["text"], "wrong")
    if what != "exit":
        with open(f"{STATE}/told", "a") as file:
            print(what, *(f"{key}={value}" for key, value in asked.items()), file=file)
    if what == "look":
        result = {"kind": "wireguard", "name": "Barn", "everything": True, "login": False,
                  "carries": [True, False], "stops": [True, True], "dns": False,
                  "left": {"commands": ["PostUp"], "others": ["Table"]}}
        if "bad" in asked["path"]:
            result = {"problem": "elsewhere", "part": "id_\u202eed25519"}
    elif what == "key":
        result = {"problem": "field",
                  "part": "private"} if asked["private"] == "wrong" else {"text": f"public-of-{asked['private']}"}
    elif what == "make":
        result = {"problem": "field",
                  "part": "endpoint"} if asked["given"].get("endpoint") == "bad" else {"name": asked["name"]}
    elif what == "add":
        vpns.append({**USUAL, "uuid": "b", "name": asked["name"]})
        result = {"uuid": "b"}
    elif what == "connect" and find(asked["uuid"])["login"]:
        find(asked["uuid"])["state"] = "changing"
        say(asked={"uuid": asked["uuid"], "secret": "password", "again": False})
    elif what == "connect":
        find(asked["uuid"]).update(state="up", silent=True)
    elif what == "answer":
        say(asked=None)
        if asked["text"] == "wrong":
            say(asked={"uuid": "o", "secret": "password", "again": True})
        elif asked["text"] == "right":
            find("o")["state"] = "up"
        else:
            find("o")["state"] = "down"
            say(failed={"uuid": "o", "reason": "secrets"})
    elif what == "disconnect":
        find(asked["uuid"]).update(state="down", silent=False)
    elif what == "remove":
        vpns.remove(find(asked["uuid"]))
    elif what == "change":
        vpn = find(asked.pop("uuid"))
        for key, value in asked.items():
            vpn[{"tailscale": "inside"}.get(key, key)] = value
    elif what == "public":
        result = {"text": "made-up-public-key"}
    tell()
    say(id=number, **result)
