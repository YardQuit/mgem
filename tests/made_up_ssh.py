#!/usr/bin/python3 -I
# SPDX-License-Identifier: GPL-3.0-or-later
"""Stands before a real sshd in the tests, as a computer that does not behave: made_up_ssh.py PORT HOW TO...

    silent            takes a connection and never says a word
    freezes N TO      passes on N bytes of the computer at port TO, and then nothing more
    changes N TO TO2  leads the first N connections to one port and all later ones to another
    lies N FILE TO    hangs up on the first N connections, before any fingerprint, with the text in a file as the reason
    floods            sends lines without end in place of the name of the program"""
import socket
import sys
import threading
import time


def passing(source, target, most=None):
    """Passes on what comes, up to so many bytes."""
    try:
        while data := source.recv(65536):
            if most is not None:
                data = data[:most]
                most -= len(data)
                if not data:
                    time.sleep(600)
            target.sendall(data)
        target.shutdown(socket.SHUT_WR)
    except OSError:
        pass


def hang_up(one, reason):
    """Ends a connection as SSH does, with the reason in the one message that is not in cipher."""
    text = b"\1" + (2).to_bytes(4) + len(reason).to_bytes(4) + reason + bytes(4)
    padding = 16 - (5 + len(text)) % 8
    with one:
        one.sendall(b"SSH-2.0-OpenSSH_10.0\r\n")
        one.recv(65536)
        one.sendall((1 + len(text) + padding).to_bytes(4) + bytes([padding]) + text + bytes(padding))
        time.sleep(1)


def serve(one, how, words, number):
    """Behaves on one connection."""
    if how == "silent":
        time.sleep(600)
    if how == "floods":
        try:
            while True:
                one.sendall(b"debug1: Server accepts key: x\r\n" * 100)
        except OSError:
            return
    if how == "lies" and number <= int(words[0]):
        with open(words[1], "rb") as file:
            hang_up(one, file.read())
        return
    port = int(words[1] if how == "changes" and number <= int(words[0]) else words[-1])
    with socket.create_connection(("127.0.0.1", port)) as real:
        threading.Thread(target=passing, args=(one, real), daemon=True).start()
        passing(real, one, int(words[0]) if how == "freezes" else None)


def main():
    """Serves until it is ended."""
    port, how, *words = sys.argv[1:]
    with socket.create_server(("127.0.0.1", int(port))) as server:
        number = 0
        while True:
            one = server.accept()[0]
            number += 1
            threading.Thread(target=serve, args=(one, how, words, number), daemon=True).start()


if __name__ == "__main__":
    main()
