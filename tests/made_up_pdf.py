#!/usr/bin/python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Writes PDFs for pdf.sh into a folder: "plain.pdf" with three pages of different sizes and links,
"tricks.pdf" with links that want out of the document, "locked.pdf" with the password "sesame", and
"marked.pdf" with four pages, bookmarks and a signature, which is only in name one, "shared.pdf" with a drawing
that only its second page shows and both name, "words.pdf" with a bookmark that is a word for qpdf,
"form.pdf" with a form on two pages, the second of them turned, "notes.pdf" and "loose.pdf" with marks of another
program, "secrets.pdf" with a word that begins with Secret in every place that is not the drawing of its other
pages, "layers.pdf" with one in a layer that is switched off,
"unread.pdf" with a page that cannot be decoded, "long.pdf" with 150 pages and bookmarks, and
"divided.pdf" with a name that goes over the ends of lines, and "risky.pdf" with words that are easily missed."""
import hashlib
import re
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


def lock():
    """Returns the object that locks a PDF with "sesame" in the oldest way, which is short, and its ID."""
    filling = bytes.fromhex("28BF4E5E4E758A4164004E56FFFA01082E2E00B6D0683E802F0CA9FE6453697A")
    padded, name = (b"sesame" + filling)[:32], b"0123456789abcdef"
    owner = rc4(hashlib.md5(padded).digest()[:5], padded)
    key = hashlib.md5(padded + owner + (-4).to_bytes(4, "little", signed=True) + name).digest()[:5]
    return (f"<< /Filter /Standard /V 1 /R 2 /P -4 /O <{owner.hex()}> /U <{rc4(key, filling).hex()}> >>",
            f"/ID [<{name.hex()}> <{name.hex()}>]")


def locked():
    """One with a password, and nothing on its page."""
    means, name = lock()
    write("locked", ["<< /Type /Catalog /Pages 2 0 R >>", "<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
                     "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 300 300] >>", means], f"/Encrypt 4 0 R {name}")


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


def stream(means, data):
    """Returns a stream as an object of a PDF."""
    return f"<< {means} /Length {len(data)} >>\nstream\n{data}\nendstream"


def secrets():
    """The first page is to be redacted. It has its resources together with the second, as many programs write them."""
    parts = {}

    def put(name, part):
        parts[name] = part

    form = "/Type /XObject /Subtype /Form /BBox [0 0 200 300]"
    tile = "/Type /Pattern /PatternType 1 /PaintType 1 /TilingType 1 /BBox [0 0 9 9] /XStep 9 /YStep 9 /Resources << >>"
    put("catalog", "<< /Type /Catalog /Pages {pages} /Outlines {outlines} /Metadata {xmp} /StructTreeRoot {structure} "
        "/MarkInfo << /Marked true >> /OpenAction << /S /JavaScript /JS (SecretScript) >> /PageLabels << /Nums [0 << "
        "/P (SecretLabel) >>] >> /Names << /EmbeddedFiles << /Names [(SecretFileName) {attached}] >> /Dests << /Kids "
        "[{places}] >> >> /AcroForm << /Fields [{person}] /XFA {xfa} /DR << >> >> /Lang (SecretLanguage) >>")
    put("pages", "<< /Type /Pages /Kids [{one} {two} {three}] /Count 3 /MediaBox [0 0 200 300] /Resources {resources} >>")
    put("one", "<< /Type /Page /Parent {pages} /Contents {first} /Thumb {thumb} /PieceInfo << /X << /Private (SecretPiece) "
        ">> >> /Metadata {xmp} /B [{bead}] /StructParents 0 /Annots [{name} {note}] >>")
    put("two", "<< /Type /Page /Parent {pages} /Contents [{second} {more}] /PieceInfo << /X << /Private (SecretPiece) >> >> "
        "/AA << /O << /S /JavaScript /JS (SecretOpened) >> >> /Metadata {xmp} "
        "/Annots [{seen} {hidden} {jump} {web} {file}] >>")
    put("three", "<< /Type /Page /Parent {pages} /Rotate 90 /Contents {third} >>")
    put("resources", "<< /Font << /F {font} /Letters {letters} >> /XObject << /Common {common} /Inner {inner} /Own {own} "
        ">> /Pattern << /Tile {tile} /Dots {dots} >> /ExtGState << /Soft {soft} >> /Properties << /Told {property} >> "
        "/Secret#4eame << /X (SecretKind) >> >>")
    put("font", "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /PieceInfo << /X (SecretFont) >> >>")
    put("letters", "<< /Type /Font /Subtype /Type3 /FontBBox [0 0 9 9] /FontMatrix [1 0 0 1 0 0] /FirstChar 65 /LastChar "
        "65 /Widths [9] /Encoding << /Differences [65 /a] >> /CharProcs << /a {letter} >> /Resources << >> >>")
    put("letter", stream("", "9 0 d0 % SecretLetter"))
    put("first", stream("", "BT /F 20 Tf 20 200 Td (SecretWords) Tj ET /Own Do /Told /Told BDC EMC"))
    put("second", stream("", "BT /F 20 Tf 20 200 Td (Kept words) Tj ET /Comm#6fn Do"))
    put("more", stream("", "/Pattern cs /Dots scn 0 0 50 50 re f"))
    put("third", stream("", "BT /F 20 Tf 20 200 Td (Third words) Tj ET"))
    # The drawing inside it is named in the resources of the page.
    put("common", stream(f"{form} /Metadata {{xmp}} /LastModified (SecretDate) /AF [{{attached}}] /Of {{one}}", "/Inner Do"))
    put("inner", stream(f"{form} /Resources {{resources}}", "BT /F 9 Tf 20 100 Td (Inner words) Tj ET"))
    put("own", stream(form, "BT /F 9 Tf 20 90 Td (SecretDrawing) Tj ET"))
    put("tile", stream(tile, "0 0 5 5 re f % SecretTile"))
    put("dots", stream(tile, "0 0 5 5 re f % Kept tile"))
    put("soft", "<< /Type /ExtGState /SMask << /S /Alpha /G {mask} >> >>")
    put("mask", stream(f"{form} /Group << /S /Transparency >>", "0 0 9 9 re f % SecretMask"))
    put("property", "<< /Said (SecretProperty) >>")
    put("thumb", stream("/Width 13 /Height 1 /BitsPerComponent 8 /ColorSpace /DeviceGray", "SecretThumb.."))
    put("bead", "<< /T << /I << /Title (SecretThread) >> >> /N {bead} /V {bead} /P {one} /R [0 0 9 9] >>")
    put("person", "<< /T (SecretPerson) /Kids [{name} {seen}] >>")
    look = "/Type /Annot /Subtype /Widget /FT /Tx /F 4 /DA (/F 12 Tf 0 g) /Parent {person}"
    put("name", f"<< {look} /T (SecretField) /V (SecretValue) /Rect [20 20 180 40] /P {{one}} >>")
    put("seen", f"<< {look} /T (SecretOther) /TU (SecretTip) /V (Seen value) /DV (SecretDefault) /Rect [20 20 180 40] "
        "/P {two} /AP << /N {value} /D {down} >> >>")
    put("value", stream("/Subtype /Form /BBox [0 0 160 20] /Resources << /Font << /F {font} >> >>",
                        "BT /F 12 Tf 2 5 Td (Seen value) Tj ET"))
    put("down", stream("/Subtype /Form /BBox [0 0 160 20]", "% SecretDown"))
    put("hidden", f"<< {look} /T (SecretHidden) /V (SecretHiddenValue) /F 32 /Rect [20 50 180 70] /AP << /N {{down}} >> >>")
    put("note", "<< /Type /Annot /Subtype /Text /Rect [20 250 44 274] /Contents (SecretNote) >>")
    put("jump", "<< /Type /Annot /Subtype /Link /Rect [20 190 90 220] /Contents (SecretLink) /Dest (SecretPlace) >>")
    put("web", "<< /Type /Annot /Subtype /Link /Rect [20 90 90 120] /A << /S /URI /URI (https://example.org/Secret) >> >>")
    put("file", "<< /Type /Annot /Subtype /FileAttachment /Rect [90 90 99 99] /FS {attached} >>")
    put("places", "<< /Limits [(SecretPlace) (SecretPlace)] /Names [(SecretPlace) << /D [{three} /XYZ 0 150 0] >>] >>")
    put("attached", "<< /Type /Filespec /F (SecretFileName) /EF << /F {inside} >> >>")
    put("inside", stream("/Type /EmbeddedFile", "SecretFile"))
    put("outlines", "<< /Type /Outlines /First {bookmark} /Last {bookmark} /Count 1 >>")
    put("bookmark", "<< /Title (SecretBookmark) /Parent {outlines} /Dest [{two} /Fit] >>")
    put("structure", "<< /Type /StructTreeRoot /K << /S /P /ActualText (SecretStructure) /Pg {one} /K 0 >> >>")
    put("xmp", stream("/Type /Metadata /Subtype /XML", "<x>SecretXmp</x>"))
    put("xfa", stream("", "<xfa>SecretXfa</xfa>"))
    put("info", "<< /Title (SecretTitle) /Author (SecretAuthor) /Company (SecretCompany) >>")
    put("before", stream("", "BT (SecretOlderState) Tj ET"))
    places = {name: f"{at} 0 R" for at, name in enumerate(parts, 1)}
    write("secrets", [re.sub(r"\{(\w+)\}", lambda found: places[found[1]], part) for part in parts.values()],
          f"/Info {places['info']}")


def layers():
    page = "/Type /Page /Parent 2 0 R /MediaBox [0 0 200 300]"
    write("layers", ["<< /Type /Catalog /Pages 2 0 R /OCProperties << /OCGs [8 0 R] /D << /OFF [8 0 R] >> >> >>",
                     "<< /Type /Pages /Kids [3 0 R 4 0 R 9 0 R] /Count 3 /Resources << /Font << /F 7 0 R >> >> >>",
                     f"<< {page} /Contents 5 0 R >>",
                     f"<< {page} /Contents 6 0 R /Resources << /Font << /F 7 0 R >> /Properties << /Off 8 0 R >> >> >>",
                     stream("", "BT /F 20 Tf 20 200 Td (One) Tj ET"),
                     stream("", "BT /F 20 Tf 20 200 Td (Two) Tj ET /OC /Off BDC BT /F 20 Tf 20 100 Td (SecretLayer) Tj ET EMC"),
                     "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>", "<< /Type /OCG /Name (SecretName) >>",
                     f"<< {page} /Contents 5 0 R >>"])


def long():
    """More objects than are packed together at once, with a bookmark for each page."""
    pages = range(150)
    parts = ["<< /Type /Catalog /Pages 2 0 R /Outlines 3 0 R >>",
             f"<< /Type /Pages /Kids [{' '.join(f'{4 + page} 0 R' for page in pages)}] /Count 150 "
             "/MediaBox [0 0 200 300] /Resources << /Font << /F << /Type /Font /Subtype /Type1 /BaseFont /Helvetica "
             ">> >> >> >>", "<< /Type /Outlines /First 304 0 R /Last 453 0 R /Count 150 >>"]
    parts += [f"<< /Type /Page /Parent 2 0 R /Contents {154 + page} 0 R >>" for page in pages]
    parts += [stream("", f"BT /F 20 Tf 20 200 Td (Page {page}) Tj ET") for page in pages]
    parts += [f"<< /Title (Mark {page}) /Parent 3 0 R /Dest [{4 + page} 0 R /Fit]"
              f"{f' /Prev {303 + page} 0 R' if page else ''}{f' /Next {305 + page} 0 R' if page < 149 else ''} >>"
              for page in pages]
    write("long", parts)


def divided():
    """A name on one line, over the end of a line, and with a hyphen there."""
    lines = ("Alice Smith was here, and so was Alice", "Smith. The third was Ali-", "ce Smith.")
    write("divided", ["<< /Type /Catalog /Pages 2 0 R >>", "<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
                      "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 400 300] /Contents 4 0 R /Resources << /Font << /F << "
                      "/Type /Font /Subtype /Type1 /BaseFont /Courier >> >> >> >>",
                      stream("", "BT /F 12 Tf 14 TL 20 250 Td " + " ".join(f"({line}) '" for line in lines) + " ET")])


def risky():
    """Words that are easily missed, one kind to a page after the first. Those that begin with Secret are not seen."""
    pages = [
        # Drawn by marks: typed on the page, and a stamp.
        ("", "", "/Annots [<< /Type /Annot /Subtype /FreeText /Rect [20 20 180 40] /AP << /N {look} >> >>]"),
        # A layer that is told of within the resources, and one in the look of a mark.
        ("/Told /Told BDC BT /F 12 Tf 20 200 Td (SecretRule) Tj ET EMC".replace("/Told /Told", "/OC /Rule"),
         "/Properties << /Rule << /Type /OCMD /OCGs {layer} /P /AllOff >> >>", ""),
        ("", "", "/Annots [<< /Type /Annot /Subtype /Stamp /Rect [20 20 180 40] /AP << /N {layered} >> >>]"),
        ("BT /F 12 Tf 20 200 Td (SecretEdge) Tj ET", "", "/CropBox [0 0 200 150]"),
        ("BT /F 12 Tf 20 200 Td (O\\222Brien and S m i t h) Tj ET", "", ""),
        # The name of a drawing that only the first page shows, as a word and as a tag.
        ("/Own BMC EMC BT /F 12 Tf 20 200 Td (see /Own) Tj ET", "/XObject << /Own {own} >>", ""),
        ("/Odd Do", "/XObject << /Odd {odd} >>", ""),
        ("BT /F 12 Tf 20 200 Td (SecretUnder) Tj ET", "", "/Annots [<< /Type /Annot /Subtype /Redact "
         "/Rect [10 190 190 220] >>]"),
        ("", "", "/Annots [<< /Type /Annot /Subtype /Widget /FT /Tx /Ff 8192 /T (p) /V (SecretPassword) "
         "/DA (/F 12 Tf 0 g) /Rect [20 20 180 40] >>]"),
    ]
    form = "/Type /XObject /Subtype /Form /BBox [0 0 160 20]"
    others = {"look": stream(f"{form} /Resources << /Font << /F {{font}} >> >>", "BT /F 12 Tf 2 5 Td (Smith typed) Tj ET"),
              "layered": stream(f"{form} /OC {{layer}} /Resources << /Font << /F {{font}} >> >>",
                                "BT /F 12 Tf 2 5 Td (SecretStamp) Tj ET"),
              "layer": "<< /Type /OCG /Name (SecretName) >>",
              "own": stream(form, "BT (SecretOwn) Tj ET"),
              # A needless key makes it look like a table of colours.
              "odd": stream(f"{form} /N 3 /Resources << /Font << /F {{font}} >> /XObject << /Own {{own}} >> >>",
                            "BT /F 12 Tf 2 5 Td (Odd words) Tj ET"),
              "font": "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>"}
    first = 3 + 2 * (len(pages) + 1)
    places = {name: f"{first + at} 0 R" for at, name in enumerate(others)}

    def tied(part):
        return re.sub(r"\{(\w+)\}", lambda found: places[found[1]], part)

    whole = [("BT /F 12 Tf 20 200 Td (Front) Tj ET", "", ""), *pages]
    write("risky", [f"<< /Type /Catalog /Pages 2 0 R /AcroForm << /NeedAppearances true /Fields [] >> /OCProperties << "
                    f"/OCGs [{places['layer']}] /D << /OFF [{places['layer']}] >> >> >>",
                    f"<< /Type /Pages /Kids [{' '.join(f'{3 + 2 * at} 0 R' for at in range(len(whole)))}] "
                    f"/Count {len(whole)} /MediaBox [0 0 200 300] >>",
                    *(part for at, (content, means, more) in enumerate(whole) for part in (
                        tied(f"<< /Type /Page /Parent 2 0 R /Contents {4 + 2 * at} 0 R /Resources << /Font << /F {{font}} "
                             f">> {means} >> {more} >>"), stream("", content))),
                    *map(tied, others.values())])


def unread():
    page = "/Type /Page /Parent 2 0 R /MediaBox [0 0 200 300] /Resources << /Font << /F 7 0 R >> >>"
    write("unread", ["<< /Type /Catalog /Pages 2 0 R >>", "<< /Type /Pages /Kids [3 0 R 4 0 R] /Count 2 >>",
                     f"<< {page} /Contents 5 0 R >>", f"<< {page} /Contents 6 0 R >>",
                     stream("", "BT /F 20 Tf 20 200 Td (One) Tj ET"), stream("/Filter /FlateDecode", "Secret"),
                     "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>"])


if __name__ == "__main__":
    plain()
    tricks()
    locked()
    marked()
    shared()
    words()
    form()
    notes()
    secrets()
    layers()
    unread()
    long()
    divided()
    risky()
