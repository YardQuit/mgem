#!/usr/bin/python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Writes PDFs for pdf.sh into a folder: "plain.pdf" with three pages of different sizes and links,
"tricks.pdf" with links that want out of the document, and "locked.pdf" with the password "sesame"."""
import hashlib
import sys

import cairo

folder = sys.argv[1]


def plain():
    surface = cairo.PDFSurface(f"{folder}/plain.pdf", 400, 600)
    surface.set_metadata(cairo.PDFMetadata.TITLE, "A plain one")
    context = cairo.Context(surface)
    context.select_font_face("Cascadia Mono")
    context.set_font_size(16)

    def line(words, high):
        context.move_to(40, high)
        context.show_text(words)

    line("The quick brown fox", 60)
    line("jumps over the lazy dog", 90)
    context.tag_begin("Link", "uri='https://example.org/a?b=c'")
    line("To the web", 200)
    context.tag_end("Link")
    context.tag_begin("Link", "dest='end'")
    line("To the end", 300)
    context.tag_end("Link")
    context.set_source_rgb(1, 0, 0)
    context.rectangle(300, 500, 60, 60)
    context.fill()
    context.set_source_rgb(0, 0, 0)
    context.show_page()
    surface.set_size(600, 400)
    line("A wide page with another fox", 60)
    context.show_page()
    surface.set_size(400, 600)
    context.tag_begin("cairo.dest", "name='end'")
    line("The end", 300)
    context.tag_end("cairo.dest")
    context.show_page()
    surface.finish()


def tricks():
    actions = ["/S /URI /URI (file:///etc/passwd)", "/S /URI /URI (javascript:alert\\(1\\))",
               "/S /Launch /F (/usr/bin/xterm)", "/S /JavaScript /JS (app.alert\\(1\\))",
               "/S /GoToR /F (other.pdf) /D [0 /Fit]", "/S /URI /URI (https://example.org/ --option)",
               "/S /URI /URI (https://example.org\\\\@example.com/)",
               "/S /URI /URI (mailto:a@example.org?attach=/etc/passwd)",
               "/S /URI /URI (mailto:a@example.org?%61ttach=/etc/passwd)", "/S /URI /URI (https:///example.org/)",
               "/S /URI /URI (HTTPS://example.org/fine)"]
    parts = ["<< /Type /Catalog /Pages 2 0 R /OpenAction << /S /Launch /F (/usr/bin/xterm) >> >>",
             "<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
             "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 300 460] /Annots [" + " ".join(
                 f"<< /Type /Annot /Subtype /Link /Rect [10 {20 + 30 * place} 90 {40 + 30 * place}] "
                 f"/A << {action} >> >>"
                 for place, action in enumerate(actions)) + "] >>"]
    write("tricks", parts)


def write(name, parts, trailer=""):
    """Writes the objects of a PDF with the table of their places."""
    data, places = b"%PDF-1.7\n", []
    for place, part in enumerate(parts, 1):
        places.append(len(data))
        data += f"{place} 0 obj\n{part}\nendobj\n".encode()
    table = len(data)
    data += f"xref\n0 {len(parts) + 1}\n0000000000 65535 f \n".encode()
    data += b"".join(f"{place:010} 00000 n \n".encode() for place in places)
    data += f"trailer << /Size {len(parts) + 1} /Root 1 0 R {trailer} >>\nstartxref\n{table}\n%%EOF\n".encode()
    with open(f"{folder}/{name}.pdf", "wb") as file:
        file.write(data)


def rc4(key, data):
    box, at = list(range(256)), 0
    for place in range(256):
        at = (at + box[place] + key[place % len(key)]) % 256
        box[place], box[at] = box[at], box[place]
    found, one, two = bytearray(), 0, 0
    for byte in data:
        one = (one + 1) % 256
        two = (two + box[one]) % 256
        box[one], box[two] = box[two], box[one]
        found.append(byte ^ box[(box[one] + box[two]) % 256])
    return bytes(found)


def locked():
    """The oldest way of locking a PDF, which is short."""
    filling = bytes.fromhex("28BF4E5E4E758A4164004E56FFFA01082E2E00B6D0683E802F0CA9FE6453697A")
    padded, name = (b"sesame" + filling)[:32], b"0123456789abcdef"
    owner = rc4(hashlib.md5(padded).digest()[:5], padded)
    key = hashlib.md5(padded + owner + (-4).to_bytes(4, "little", signed=True) + name).digest()[:5]
    write("locked", ["<< /Type /Catalog /Pages 2 0 R >>", "<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
                     "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 300 300] >>",
                     f"<< /Filter /Standard /V 1 /R 2 /P -4 /O <{owner.hex()}> /U <{rc4(key, filling).hex()}> >>"],
          f"/Encrypt 4 0 R /ID [<{name.hex()}> <{name.hex()}>]")


plain()
tricks()
locked()
