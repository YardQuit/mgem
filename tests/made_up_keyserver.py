#!/usr/bin/python3 -I
# SPDX-License-Identifier: GPL-3.0-or-later
"""A key server for the tests, on this computer alone: made_up_keyserver.py PORT FOLDER. What is asked goes to the file
"log" in the folder. The file "index" there is the answer to a search, and FINGERPRINT.asc the key of that name; without
one the answer is that there is none. What is sent to it is kept as "sent"."""
import http.server
import os
import sys
import urllib.parse

FOLDER = sys.argv[2]


class Answers(http.server.BaseHTTPRequestHandler):
    """Answers one request."""

    def note(self, text):
        """Writes down what was asked."""
        with open(os.path.join(FOLDER, "log"), "a", encoding="utf-8") as file:
            file.write(text + "\n")

    def do_GET(self):
        """Looks for keys or hands one out."""
        asked = urllib.parse.parse_qs(urllib.parse.urlparse(self.path).query)
        what, name = asked["op"][0], asked["search"][0]
        self.note(f"{what} {name}")
        path = os.path.join(FOLDER, "index" if what == "index" else os.path.basename(name).removeprefix("0x") + ".asc")
        if not os.path.exists(path):
            self.send_error(404)
            return
        with open(path, "rb") as file:
            data = file.read()
        self.send_response(200)
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_POST(self):
        """Takes a key."""
        data = self.rfile.read(int(self.headers["Content-Length"]))
        self.note("sent")
        with open(os.path.join(FOLDER, "sent"), "wb") as file:
            file.write(urllib.parse.parse_qs(data)[b"keytext"][0])
        self.send_response(200)
        self.send_header("Content-Length", "0")
        self.end_headers()

    def log_message(self, *_):
        """Is quiet."""


http.server.HTTPServer(("127.0.0.1", int(sys.argv[1])), Answers).serve_forever()
