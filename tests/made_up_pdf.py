#!/usr/bin/python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Writes PDFs for pdf.sh into a folder: "plain.pdf" with three pages of different sizes and links,
"tricks.pdf" with links that want out of the document, "locked.pdf" with the password "sesame", and
"marked.pdf" with four pages, bookmarks and a signature, which is only in name one, "shared.pdf" with a drawing
that only its second page shows and both name, "words.pdf" with a bookmark that is a word for qpdf,
"form.pdf" with a form on two pages, the second of them turned, and "notes.pdf" and "loose.pdf"
with marks of another program."""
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


def marked():
    pages = range(1, 5)
    parts = ["<< /Type /Catalog /Pages 2 0 R /Outlines 11 0 R /Dests << /third [5 0 R /Fit] >> "
             "/AcroForm << /Fields [17 0 R] /SigFlags 3 >> >>",
             "<< /Type /Pages /Kids [3 0 R 4 0 R 5 0 R 6 0 R] /Count 4 /MediaBox [0 0 200 300] "
             "/Resources << /Font << /F << /Type /Font /Subtype /Type1 /BaseFont /Helvetica >> >> >> >>"]
    parts += [f"<< /Type /Page /Parent 2 0 R /Contents {6 + page} 0 R"
              f"{' /Rotate 90' if page == 4 else ''}{' /Annots [17 0 R]' if page == 1 else ''} >>" for page in pages]
    for page in pages:
        words = f"BT /F 20 Tf 20 200 Td (Number {page}) Tj ET"
        parts.append(f"<< /Length {len(words)} >>\nstream\n{words}\nendstream")
    # First, with Second and the web below it; Third, by a name; Second again, with Fourth below it.
    parts += ["<< /Type /Outlines /First 12 0 R /Last 15 0 R /Count 5 >>",
              "<< /Title (First) /Parent 11 0 R /Next 14 0 R /First 13 0 R /Last 18 0 R /Count 2 /Dest [3 0 R /Fit] >>",
              "<< /Title (Second) /Parent 12 0 R /Next 18 0 R /Dest [4 0 R /Fit] >>",
              "<< /Title (Third) /Parent 11 0 R /Prev 12 0 R /Next 15 0 R /A << /S /GoTo /D /third >> >>",
              "<< /Title (Second again) /Parent 11 0 R /Prev 14 0 R /First 16 0 R /Last 16 0 R /Count -1 "
              "/Dest [4 0 R /Fit] >>",
              "<< /Title (Fourth) /Parent 15 0 R /Dest [6 0 R /Fit] >>",
              "<< /Type /Annot /Subtype /Widget /FT /Sig /T (Signed) /Rect [10 10 90 40] /P 3 0 R /V 19 0 R >>",
              "<< /Title (Web) /Parent 12 0 R /Prev 13 0 R /A << /S /URI /URI (https://example.org/) >> >>",
              "<< /Type /Sig /Filter /Adobe.PPKLite /SubFilter /adbe.pkcs7.detached /ByteRange [0 1 2 3] /Contents <00> >>"]
    write("marked", parts)


def shared():
    means = "/Resources << /XObject << /Drawing 7 0 R >> >>"
    drawing = "BT (Hidden drawing) Tj ET"
    write("shared", ["<< /Type /Catalog /Pages 2 0 R >>", "<< /Type /Pages /Kids [3 0 R 4 0 R] /Count 2 >>",
                     f"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 200 300] /Contents 5 0 R {means} >>",
                     f"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 200 300] /Contents 6 0 R {means} >>",
                     "<< /Length 13 >>\nstream\n0 0 9 9 re f \nendstream", "<< /Length 11 >>\nstream\n/Drawing Do\nendstream",
                     f"<< /Type /XObject /Subtype /Form /BBox [0 0 9 9] /Length {len(drawing)} >>\n"
                     f"stream\n{drawing}\nendstream"])


def words():
    write("words", ["<< /Type /Catalog /Pages 2 0 R /Outlines 5 0 R >>",
                    "<< /Type /Pages /Kids [3 0 R 4 0 R] /Count 2 /MediaBox [0 0 200 300] >>",
                    "<< /Type /Page /Parent 2 0 R >>", "<< /Type /Page /Parent 2 0 R >>",
                    "<< /Type /Outlines /First 6 0 R /Last 6 0 R /Count 1 >>",
                    "<< /Title (One) /Parent 5 0 R /Dest [4 0 R /Fit] /Next (s\\n--show-npages) >>"])


def form():
    look = "/Type /Annot /Subtype /Widget /F 4 /DA (/F 12 Tf 0 g)"
    box = "/AS /Off /AP << /N << /{} 18 0 R /Off 19 0 R >> >>"
    fields = [f"{look} /FT /Tx /T (name) /TU (Your name) /MaxLen 20 /Rect [20 360 200 380]",
              f"{look} /FT /Tx /Ff 4096 /T (story) /V (Old) /Rect [20 290 200 350]",
              f"{look} /FT /Btn /T (agree) /V /Off /Rect [20 260 40 280] {box.format('Yes')}",
              "/FT /Btn /Ff 49152 /T (colour) /V /Off /Kids [9 0 R 10 0 R]",
              f"{look} /Parent 8 0 R /Rect [20 230 40 250] {box.format('Red')}",
              f"{look} /Parent 8 0 R /Rect [60 230 80 250] {box.format('Blue')}",
              f"{look} /FT /Ch /Ff 131072 /T (land) /Opt [(Here) (There) [(x) (Far)]] /V (Here) "
              "/Rect [20 200 200 220]",
              f"{look} /FT /Ch /Ff 2097152 /T (many) /Opt [(One) (Two) (Three)] /Rect [20 140 200 190]",
              f"{look} /FT /Tx /Ff 1 /T (fixed) /V (Fixed) /Rect [20 110 200 130]",
              f"{look} /FT /Ch /Ff 393216 /T (own) /Opt [(A) (B)] /Rect [20 80 200 100]",
              f"{look} /FT /Tx /T (turned) /Rect [20 360 200 380]",
              f"{look} /FT /Btn /Ff 65536 /T (send) /A << /S /SubmitForm /F (https://example.org/) >> "
              "/Rect [20 50 80 70]",
              f"{look} /FT /Tx /Ff 8192 /T (secret) /Rect [100 50 200 70]"]
    names = [f"{place} 0 R" for place in range(5, 5 + len(fields))]
    write("form", ["<< /Type /Catalog /Pages 2 0 R /AcroForm << /DA (/F 12 Tf 0 g) /DR << /Font << /F 20 0 R >> >> "
                   f"/Fields [{' '.join(name for name in names if name not in ('9 0 R', '10 0 R'))}] >> >>",
                   "<< /Type /Pages /Kids [3 0 R 4 0 R] /Count 2 /MediaBox [0 0 300 400] /Resources << >> >>",
                   "<< /Type /Page /Parent 2 0 R "
                   f"/Annots [{' '.join(name for name in names if name not in ('8 0 R', '15 0 R'))}] >>",
                   "<< /Type /Page /Parent 2 0 R /Rotate 90 /CropBox [10 20 290 390] /Annots [15 0 R] >>",
                   *(f"<< {field} >>" for field in fields),
                   *(f"<< /Type /XObject /Subtype /Form /BBox [0 0 20 20] /Length 14 >>\nstream\n2 2 16 16 re {how}\n"
                     "endstream" for how in "fS"),
                   "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>"])


def notes():
    note = "/Type /Annot /Subtype /Text /Name /Comment"
    write("notes", ["<< /Type /Catalog /Pages 2 0 R >>", "<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
                    "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 400 600] /Annots [4 0 R 5 0 R 6 0 R 7 0 R 8 0 R] >>",
                    f"<< {note} /Rect [50 500 74 524] /Contents (Theirs) /T (Somebody) /Popup 5 0 R >>",
                    "<< /Type /Annot /Subtype /Popup /Rect [100 400 300 500] /Parent 4 0 R >>",
                    f"<< {note} /Rect [50 400 74 424] /Contents (Hidden) /F 2 >>",
                    f"<< {note} /Rect [50 300 74 324] /Contents (Locked) /F 128 >>",
                    "<< /Type /Annot /Subtype /Underline /Rect [50 200 150 220] /C [1 0 0] "
                    "/QuadPoints [50 220 150 220 50 200 150 200] >>"])
    # Written into the list of the page, one that is far larger than the page, and one with a very long text.
    write("loose", ["<< /Type /Catalog /Pages 2 0 R >>", "<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
                    "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 400 600] /Annots [4 0 R "
                    f"<< {note} /Rect [50 400 74 424] /Contents (Loose) >> 5 0 R] >>",
                    f"<< {note} /Rect [-20000000 0 20000000 24] /Contents (Wide) >>",
                    f"<< {note} /Rect [50 300 74 324] /Contents ({'a' * 100_001}) >>"])


plain()
tricks()
locked()
marked()
shared()
words()
form()
notes()
