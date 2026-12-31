#!/usr/bin/python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Asks the real PAM, by greeter/mgem-greeter.pam, who gets in at the login screen, as greetd does.

Makes accounts, so it is run by "dev root", as the root of a container that is thrown away.
"""
import ctypes
import os
import subprocess
import sys

if os.environ.get("THROWAWAY_CONTAINER") != "1" or os.getuid() != 0:
    sys.exit("This is for the root of a container that is thrown away.")

PASSWORD = "open sesame"
pam, libc = ctypes.CDLL("libpam.so.0"), ctypes.CDLL(None)
libc.calloc.restype = libc.strdup.restype = ctypes.c_void_p


class Response(ctypes.Structure):
    """What PAM gets for one question."""
    _fields_ = [("text", ctypes.c_void_p), ("code", ctypes.c_int)]


TALK = ctypes.CFUNCTYPE(ctypes.c_int, ctypes.c_int, ctypes.c_void_p, ctypes.POINTER(ctypes.POINTER(Response)),
                        ctypes.c_void_p)


class Conversation(ctypes.Structure):
    """How PAM asks."""
    _fields_ = [("talk", TALK), ("data", ctypes.c_void_p)]


def asked(password):
    """Returns what answers every question of PAM's with this password. PAM frees the answers."""
    def talk(count, _messages, answers, _data):
        made = ctypes.cast(libc.calloc(count, ctypes.sizeof(Response)), ctypes.POINTER(Response))
        for at in range(count):
            made[at].text = libc.strdup(password.encode())
        answers[0] = made
        return 0
    return TALK(talk)


def gets_in(name, password):
    """Returns whether the password is right, and whether PAM then lets the account in."""
    talk, handle = asked(password), ctypes.c_void_p()
    if pam.pam_start(b"mgem-greeter", name.encode(), ctypes.byref(Conversation(talk, None)), ctypes.byref(handle)) != 0:
        sys.exit("PAM does not start")
    right = pam.pam_authenticate(handle, 0) == 0
    let_in = right and pam.pam_acct_mgmt(handle, 0) == 0
    pam.pam_end(handle, 0)
    return right, let_in


with open(os.path.join(os.path.dirname(__file__), "../greeter/mgem-greeter.pam"), encoding="utf-8") as service:
    with open("/etc/pam.d/mgem-greeter", "w", encoding="utf-8") as placed:
        placed.write(service.read())
failed = False
for name, shell, password, wanted in (
        ("anna", "/bin/bash", PASSWORD, (True, True)), ("empty", "", PASSWORD, (True, True)),
        ("anna", "/bin/bash", "wrong", (False, False)), ("shut", "/usr/sbin/nologin", PASSWORD, (True, False)),
        ("other", "/opt/fish", PASSWORD, (True, False))):
    if subprocess.run(["id", name], capture_output=True, check=False).returncode != 0:
        subprocess.run(["useradd", "-s", shell, name], check=True, capture_output=True)
        subprocess.run(["chpasswd"], input=f"{name}:{PASSWORD}", text=True, check=True, capture_output=True)
    got = gets_in(name, password)
    failed |= got != wanted
    about = f"{name}, shell '{shell}', password '{password}'"
    print(f"PASS {about}" if got == wanted else f"FAIL {about}: {got}, not {wanted}")
sys.exit(failed)
