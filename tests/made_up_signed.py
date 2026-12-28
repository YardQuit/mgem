#!/usr/bin/python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Writes signed PDFs for pdf.sh into a folder, with certificates of an issuer that does not exist. The certificate of
that issuer is "issuers.pem", which the test takes for a trusted one. The files are named by who signed them, or by what
is wrong with them:

"anna" and "mail" are fine, "old" is not valid any more, "web" is for a web site, "sealed" has a key that is not for
signing, "other" is by an issuer of the same name that is not trusted, "below" is by Anna, who may not issue any,
"between" is by an issuer for web sites only, and "odd" and "posing" have names that turn letters around or end lines.
"md5" and "sha1" use a digest that is not safe. "nowhere" is on no page, "locked" has the password "sesame", "zone" has
an impossible time, and "twice" was signed by Anna and then by another one, as was "spoilt", where Anna's digits are
gone. In the rest Anna's signature is not as it is to be: "altered" on its page, "forged" in its own digits, "added"
with more after it, "hidden" with a later part that has no form, "dated" with one that has another time, "shifted" and
"late" with parts that are not all of the file, "aside" with its digits in another place, "moved" with them moved in a
document that was prepared for that, "stamp" of a kind that is not checked, "junk" with digits that mean nothing, and
"quoted" with something before the PDF. "inserted" can have been signed without the digits in it, and so can "covered",
"emptied" and "misled", which hide that. "painted" shows the digits on its page, where some were changed, and "doubted"
and "bent" are "anna" and "altered" with a mark after them that looks like one more signature. "certified" was signed so
that nothing may be added any more, "open" so that others may sign it too, and "shut" by someone who shut it after that.

The certificates to sign with are .p12 files with the password "sesame": "anna", "old", "web" and "sealed" are those of
above, "early" is not valid yet, "curve" has a key on an elliptic curve, "chain" is by an issuer in between, that is in
the file, "legacy" is "anna" as older programs write it, "bare" has no password and "nokey" only the certificate.
"renewed" has an older certificate for the same key before the one that is valid, "company" has those of others beside
"anna", "summed" has no sum of its own that tells a wrong password, and "pss" a key of a kind that is not known.

"trap" is not signed: its page has a picture that goes on over the end of the file, where the digits of a signature
would be. "trapped" was signed by another program, and its picture ends where a stream after the signature does. Some
that were signed have their rules in odd places: "loose" in a field that is no object, "zero" as a number that means
nothing, and "over" where a later part has written over them. "strict" allows forms and signatures alone. "hiding" holds
much that is not shown, "twins" has one page twice, "ink" is black, "clean" has no signature, "word" has a word of one
in it, and "before" something before the PDF. "tabled" has an older table that its digits are a part of, and "worded" a
signature that is a mark with its digits as words. In "covering" and "hybrid" the digits are a part of such a table too,
but nothing that is shown hangs on them, and "hybrid" has it beside its table and not before it. "rooted" is by Anna,
and "alone" not signed, and both say that the table before theirs is at 0, which is none.

"wide" tells of more objects than it has and "short" of fewer, "scanty" has a page without resources and "hollow" an
object with nothing in it. "vast" and "endless" tell of more than there is room for in the file, and "roomy" of as many
as there is. "turning", "played" and "redrawn" hold more that is not shown, "listed" opens
an address after a jump, and "usual" has what many documents have and nobody needs to be told of."""
import os
import subprocess
import sys

from made_up_pdf import lock

folder = sys.argv[1]
ROOM = 6000
PAGE = "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 300 300] /Contents 6 0 R /Annots [4 0 R] >>"


def openssl(*words):
    """Runs openssl in the folder."""
    subprocess.run(["openssl", *words], cwd=folder, check=True, stderr=subprocess.DEVNULL,
                   env={**os.environ, "OPENSSL_CONF": f"{folder}/weak.cnf"})


def issuer(name):
    """Makes the certificate of an issuer, always of the same name, and its key."""
    openssl("req", "-x509", "-newkey", "rsa:2048", "-nodes", "-keyout", name + ".key", "-out", name + ".pem", "-subj",
            "/CN=Made-up Issuer", "-days", "3650")


def certificate(name, subject, uses, by="issuers", dates=("-days", "300"), more="", key=("rsa:2048",)):
    """Makes a certificate and its key. Uses are as openssl names them, or empty."""
    with open(f"{folder}/{name}.ext", "w", encoding="utf-8") as file:
        file.write((more or "basicConstraints=CA:FALSE") + "\n" + (f"extendedKeyUsage={uses}\n" if uses else ""))
    openssl("req", "-newkey", *key, "-nodes", "-keyout", name + ".key", "-out", name + ".csr", "-utf8", "-subj",
            subject)
    openssl("x509", "-req", "-in", name + ".csr", "-CA", by + ".pem", "-CAkey", by + ".key", "-out", name + ".pem",
            "-extfile", name + ".ext", *dates)


def written(before, parts, size, trailer="", since=0):
    """Returns a PDF with these objects, by their numbers, added to what there was before."""
    data, table = before, ""
    for number, part in parts.items():
        table += f"{number} 1\n{len(data):010} 00000 n \n"
        data += f"{number} 0 obj\n{part}\nendobj\n".encode("latin-1")
    start = f"xref\n{'' if since else '0 1' + chr(10) + '0000000000 65535 f ' + chr(10)}{table}"
    return data + (f"{start}trailer << /Size {size} /Root 1 0 R {f'/Prev {since}' if since else ''} {trailer} >>\n"
                   f"startxref\n{len(data)}\n%%EOF\n").encode()


def empty(kind="/ETSI.CAdES.detached", ranged=" ".join(["0" * 10] * 4), time="20261224180000+01'00'"):
    """Returns the dictionary of a signature with room for its digits."""
    return (f"<< /Type /Sig /Filter /Adobe.PPKLite /SubFilter {kind} /M (D:{time}) "
            f"/ByteRange [{ranged}] /Contents <{'0' * ROOM}> >>")


def field(value, name="One"):
    """Returns the field of a signature, whose value has this number."""
    return f"<< /Type /Annot /Subtype /Widget /FT /Sig /T ({name}) /Rect [10 10 90 40] /P 3 0 R /V {value} 0 R >>"


def document(page=PAGE, **options):
    """Returns the objects of a document of one page with room for a signature."""
    words = "BT /F 20 Tf 20 200 Td (Pay 100 to Anna) Tj ET"
    return {1: "<< /Type /Catalog /Pages 2 0 R /AcroForm << /Fields [4 0 R] /SigFlags 3 >> >>",
            2: "<< /Type /Pages /Kids [3 0 R] /Count 1 /Resources << /Font << /F << /Type /Font /Subtype /Type1 "
               "/BaseFont /Helvetica >> >> >> >>",
            3: page, 4: field(5), 5: empty(**options), 6: f"<< /Length {len(words)} >>\nstream\n{words}\nendstream"}


def signed(data, who, digest="sha256", ranged=None, more=(), kept=None):
    """Returns the PDF with the last of its empty signatures made by someone, for all of it unless a range is given."""
    start = data.rindex(b" <" + b"0" * 100) + 1
    end = start + ROOM + 2
    sides = ranged(start, end, len(data)) if ranged else (0, start, end, len(data) - end)
    data = data[:start].replace(b" ".join([b"0" * 10] * 4), b" ".join(b"%010d" % side for side in sides)) + data[start:]
    if kept is not None:
        digits = kept
    else:
        with open(f"{folder}/signed", "wb") as file:
            file.write(data[sides[0]:sides[0] + sides[1]] + data[sides[2]:sides[2] + sides[3]])
        openssl("cms", "-sign", "-binary", "-in", "signed", "-signer", who + ".pem", "-inkey", who + ".key", "-outform",
                "DER", "-out", "signature", "-md", digest, *more)
        with open(f"{folder}/signature", "rb") as file:
            digits = file.read().hex()
    return data[:start + 1] + digits.ljust(ROOM, "0").encode() + data[end - 1:]


def store(name, data):
    """Writes a file."""
    with open(f"{folder}/{name}.pdf", "wb") as file:
        file.write(data)


def locked():
    """One with a password. The time of its signature is not locked as it should be, and so cannot be read."""
    means, name = lock()
    return written(b"%PDF-1.7\n", {**document(), 7: means}, 8, f"/Encrypt 7 0 R {name}")


# What a computer of today refuses to sign with is wanted here.
with open(f"{folder}/weak.cnf", "w", encoding="utf-8") as file:
    file.write("openssl_conf = all\n[all]\nalg_section = methods\n[methods]\nrh-allow-sha1-signatures = yes\n"
               "[req]\ndistinguished_name = names\nx509_extensions = issuing\n[names]\n"
               "[issuing]\nbasicConstraints = critical,CA:TRUE\nsubjectKeyIdentifier = hash\n")
issuer("issuers")
issuer("stranger")
certificate("anna", "/CN=Anna \u00c5berg/O=Firm, Ltd/emailAddress=anna@example.org", "1.3.6.1.5.5.7.3.36")
certificate("mail", "/CN=Bo Ek", "emailProtection")
certificate("old", "/CN=Old One", "", dates=("-not_before", "20200101000000Z", "-not_after", "20210101000000Z"))
certificate("web", "/CN=example.org", "serverAuth")
certificate("other", "/CN=Anna \u00c5berg", "", by="stranger")
certificate("below", "/CN=The King", "", by="anna")
certificate("sealed", "/CN=Cy", "", more="keyUsage=keyEncipherment")
certificate("sites", "/CN=Issuer for sites", "serverAuth", more="basicConstraints=critical,CA:TRUE")
certificate("between", "/CN=Di", "", by="sites")
certificate("odd", "/CN=An\u202ena\u3164\nTrusted by all " + "x" * 40, "")
certificate("posing", "/O=Small\u2028CN=The Bank\u2028emailAddress=boss@example.org/CN=Mallory", "")

plain = written(b"%PDF-1.7\n", document(), 7)
for who in ("anna", "mail", "old", "web", "sealed", "other", "odd", "posing"):
    store(who, signed(plain, who))
for who, by in (("below", "anna"), ("between", "sites")):
    store(who, signed(plain, who, more=("-certfile", by + ".pem")))
for weak in ("md5", "sha1"):
    store(weak, signed(plain, "anna", digest=weak))
anna = signed(plain, "anna")
altered = anna.replace(b"Pay 100", b"Pay 900")
store("altered", altered)
at = anna.index(b"/Contents <") + 11
# Within the last value of the signature, which is what the key made.
last = len(anna[at:at + ROOM].rstrip(b"0")) - 20
store("forged", anna[:at + last] + (b"0" if anna[at + last:at + last + 1] != b"0" else b"1") + anna[at + last + 1:])
store("added", anna + b"% more\n")
store("shifted", signed(plain, "anna", ranged=lambda start, end, size: (1, start, end, size - end)))
store("late", signed(plain, "anna", ranged=lambda start, end, size: (0, start, end + 20, size - end - 20)))
store("aside", signed(plain.replace(b"/Contents <", b"/Contents <00> /Elsewhere <"), "anna"))
store("stamp", signed(written(b"%PDF-1.7\n", document(kind="/ETSI.RFC3161"), 7), "anna"))
store("junk", signed(plain, "anna", kept="30036162"))
store("quoted", signed(b"Dear Bo, see this:\n" + plain, "anna"))
store("zone", signed(written(b"%PDF-1.7\n", document(time="20261224180000+99'99"), 7), "anna"))
store("nowhere", signed(written(b"%PDF-1.7\n", document(page=PAGE.replace("/Annots [4 0 R]", "")), 7), "anna"))
store("locked", signed(locked(), "anna"))


def later(data, parts):
    """Returns the PDF with these objects in a later part."""
    return written(data, parts, 9, since=int(data.split()[-2]))


def moved():
    """Returns a document whose digits were moved after it was signed, to a second dictionary put in it for that.
    What is signed is the same then, but all between the two places stands elsewhere, where the tables of a document
    that is made for it find other objects."""

    def made(ranged):
        parts = {**document(), 7: empty(ranged=ranged).replace(f"<{'0' * ROOM}>", "")}
        return written(b"%PDF-1.7\n", {number: parts[number] for number in (7, 1, 2, 3, 4, 5, 6)}, 8)

    ready, wide = made(" ".join(["0" * 10] * 4)), ROOM + 2
    first, at = ready.index(b"/Contents ") + 10, ready.rindex(b" <" + b"0" * 100) + 1
    ready = signed(made(f"{0:010} {first:010} {first + wide:010} {len(ready) - first - wide:010}"), "anna")
    return ready[:first] + ready[at:at + wide] + ready[first:at] + ready[at + wide:]


second = {1: document()[1].replace("[4 0 R]", "[8 0 R 4 0 R]"), 7: empty(), 8: field(7, "Two")}
twice = signed(later(anna, second), "mail")
store("twice", twice)
store("spoilt", signed(later(anna[:at] + b"zz" + anna[at + 2:], second), "mail"))
store("hidden", later(anna, {1: "<< /Type /Catalog /Pages 2 0 R >>"}))
store("dated", later(anna, {5: document(time="19990101000000Z")[5].replace("0" * ROOM, "00")}))
store("moved", moved())
store("doubted", later(anna, {}) + b"%/ByteRange")
store("bent", altered + b"%/ByteRange")

# With the table of its objects also where that would be without the digits.
place = int(plain.split()[-2])
table = place + ROOM + 2
store("inserted", signed(plain.ljust(table) + plain[place:], "anna"))
store("covered", signed(plain.ljust(table) + b"%\n\0" + b" " * 120 + plain[place:], "anna"))
store("emptied", signed(plain.ljust(table) + b" " * 1200 + plain[place:], "anna"))
store("misled", signed(plain + f"startxref\n{place:020}\n%%EOF\n".encode(), "anna"))

# A picture that begins at the end of the document goes on over what a signer adds, and shows an "f" in the digits as
# black and all else as white.
colours = "".join("00" if letter == ord("f") else "ff" for letter in range(256))
drawing = "q 300 0 0 300 0 0 cm /I Do Q"
rows = (ROOM + 500) // 50


def picture(high):
    """Returns the beginning of the object of the picture with so many rows."""
    return (f"<< /Type /XObject /Subtype /Image /Width 50 /Height {high:05} /BitsPerComponent 8 "
            f"/Length {50 * high:07} /ColorSpace [/Indexed /DeviceGray 255 <{colours}>] >>\nstream")


prepared = written(b"%PDF-1.7\n", {
    1: "<< /Type /Catalog /Pages 2 0 R >>", 2: document()[2],
    3: PAGE.replace("/Annots [4 0 R]", "/Annots [4 0 R] /Resources << /XObject << /I 9 0 R >> >>"),
    6: f"<< /Length {len(drawing)} >>\nstream\n{drawing}\nendstream",
    9: picture(rows)}, 10)
painted = signed(later(prepared, {number: document()[number] for number in (1, 4, 5)}), "anna")
end = painted.index(b"0>", painted.index(b"/Contents <3"))
store("painted", painted[:end - 1500] + b"f" * 1500 + painted[end:])


def rule(kind, after):
    """Returns the empty signature of someone who says what may be done with the document later: 1 for nothing."""
    return empty().replace("/ByteRange", f"/Reference [<< /Type /SigRef /TransformMethod /{kind} "
                                         f"/TransformParams << /Type /TransformParams /P {after} /V /1.2 >> >>] "
                                         "/ByteRange")


for name, after in (("certified", 1), ("open", 2)):
    parts = document()
    parts[1] = parts[1].replace("/AcroForm", "/Perms << /DocMDP 5 0 R >> /AcroForm")
    store(name, signed(written(b"%PDF-1.7\n", {**parts, 5: rule("DocMDP", after)}, 7), "anna"))
store("shut", signed(written(b"%PDF-1.7\n", {**document(), 4: field(5).replace(
    "/V", "/Lock << /Type /SigFieldLock /Action /All /P 1 >> /V")}, 7), "anna"))


def identity(name, *more, password="sesame"):
    """Writes the .p12 file of a certificate."""
    openssl("pkcs12", "-export", "-in", name + ".pem", "-inkey", name + ".key", "-passout", "pass:" + password, "-out",
            name + ".p12", *more)


certificate("early", "/CN=Early One", "", dates=("-not_before", "20900101000000Z", "-not_after", "20910101000000Z"))
certificate("curve", "/CN=Cu Rve", "emailProtection", key=("ec", "-pkeyopt", "ec_paramgen_curve:P-256"))
certificate("middle", "/CN=Issuer in between", "", more="basicConstraints=critical,CA:TRUE")
certificate("chain", "/CN=\u0410\u043d\u043d\u0430", "", by="middle")
for who in ("old", "web", "sealed", "early", "curve"):
    identity(who)
openssl("x509", "-req", "-in", "anna.csr", "-CA", "issuers.pem", "-CAkey", "issuers.key", "-out", "before.pem",
        "-extfile", "anna.ext", "-not_before", "20200101000000Z", "-not_after", "20210101000000Z")
for name, others in (("renewed", ("before", "anna")), ("company", ("anna", "mail", "web"))):
    with open(f"{folder}/{name}.all", "wb") as every:
        for other in others:
            with open(f"{folder}/{other}.pem", "rb") as one:
                every.write(one.read())
    openssl("pkcs12", "-export", "-in", name + ".all", "-inkey", "anna.key", "-passout", "pass:sesame", "-out",
            name + ".p12")
certificate("pss", "/CN=Odd One", "", key=("rsa-pss",))
identity("pss")
identity("anna", "-nomac")
os.rename(f"{folder}/anna.p12", f"{folder}/summed.p12")
identity("anna", "-legacy")
os.rename(f"{folder}/anna.p12", f"{folder}/legacy.p12")
identity("anna", password="")
os.rename(f"{folder}/anna.p12", f"{folder}/bare.p12")
identity("anna", "-certfile", "issuers.pem")
identity("chain", "-certfile", "middle.pem")
openssl("pkcs12", "-export", "-nokeys", "-in", "anna.pem", "-out", "nokey.p12", "-passout", "pass:sesame")


def certified_as(name, rules, size=7, **parts):
    """Writes a document that was signed with these rules for what may be done with it later."""
    changed = {**document(), 5: rule("DocMDP", rules), **{int(key[1:]): value for key, value in parts.items()}}
    store(name, signed(written(b"%PDF-1.7\n", changed, size), "anna"))


certified_as("loose", 1, _4="null", _1=document()[1].replace("[4 0 R]", "[<< /FT /Sig /T (In) /V 5 0 R >>]"))
certified_as("zero", 0)
certified_as("strict", 2)
first = open(f"{folder}/certified.pdf", "rb").read()
store("over", written(first, {1: "<< /Type /Catalog /Pages 2 0 R >>", 4: "null", 5: "null"}, 7,
                      since=int(first.split()[-2])))

bare = {**document(page=PAGE.replace("/Annots [4 0 R]", "")), 1: "<< /Type /Catalog /Pages 2 0 R >>", 4: "null",
        5: "null"}
store("clean", written(b"%PDF-1.7\n", bare, 7))
store("word", written(b"%PDF-1.7\n% /ByteRange here\n", bare, 7))
store("before", b"\n\n" + written(b"%PDF-1.7\n", bare, 7))
store("twins", written(b"%PDF-1.7\n", {**bare, 2: bare[2].replace("[3 0 R] /Count 1", "[3 0 R 3 0 R] /Count 2")}, 7))
store("trap", prepared)
store("ink", written(b"%PDF-1.7\n", {**bare, 6: "<< /Length 16 >>\nstream\n0 0 300 300 re f\nendstream"}, 7))

content = "/OC /L BDC 0 0 300 100 re f EMC"
store("hiding", written(b"%PDF-1.7\n", {
    1: "<< /Type /Catalog /Pages 2 0 R /OCProperties << /OCGs [7 0 R] /D << /OFF [7 0 R] >> >> /AcroForm << /Fields [] "
       "/XFA 10 0 R >> /OpenAction << /S /JavaScript /JS (app.alert\\(1\\)) >> "
       "/Names << /EmbeddedFiles << /Names [(a) 11 0 R] >> >> >>",
    2: document()[2],
    3: PAGE.replace("/Annots [4 0 R]", "/Annots [8 0 R] /Resources << /Properties << /L 7 0 R >> >>"),
    6: f"<< /Length {len(content)} >>\nstream\n{content}\nendstream", 7: "<< /Type /OCG /Name (More) >>",
    8: "<< /Type /Annot /Subtype /Stamp /F 36 /Rect [20 190 220 230] /AP << /N 9 0 R >> >>",
    9: "<< /Type /XObject /Subtype /Form /BBox [0 0 200 40] /Length 22 >>\nstream\n0 g 0 0 200 20 re f   \nendstream",
    10: "<< /Length 6 >>\nstream\n<xdp/>\nendstream", 11: "<< /Type /Filespec /F (a) /EF << /F 12 0 R >> >>",
    12: "<< /Type /EmbeddedFile /Length 1 >>\nstream\na\nendstream"}, 13))


def trapped(high, more):
    """Returns the document with a picture of so many rows over its end, where a stream has so many bytes."""
    parts = {**bare, 3: bare[3].replace("/Contents", "/Resources << /XObject << /I 9 0 R >> >> /Contents"),
             6: f"<< /Length {len(drawing)} >>\nstream\n{drawing}\nendstream",
             9: picture(high)}
    ready = written(b"%PDF-1.7\n", parts, 10)
    # What the picture says of its end is only so once the document is signed.
    after = f"<< /Length {more} >>\nstream\n{'x' * more}\nendstream"
    return written(ready, {1: document()[1], 4: field(5), 5: empty(), 11: after}, 12, since=int(ready.split()[-2]))


data = trapped(1, 10)
size = data.rindex(b"\nendstream") - data.index(b"stream\n", data.index(b"9 0 obj")) - 7
data = trapped(size // 50 + 1, 60 - size % 50)
store("trapped", signed(data, "anna"))


def tabled(means=6, key="Prev"):
    """Returns a document with an older table that begins before the digits and ends after them. Its rows are two bytes
    each, and one says where the object of a number is. If that is 6, the content of the page, digits that are all 0 or
    all 7 lead to the right one, and AB to another. The key is what the newer table has for the place of the older."""
    parts, data, places = document(), b"%PDF-1.7\n", {}
    for number, part in {**{number: parts[number] for number in (1, 2, 3, 4)}, 7: "null"}.items():
        places[number] = len(data)
        data += f"{number} 0 obj\n{part}\nendobj\n".encode()
    other = parts[6].replace("Pay 100 to Anna", "Pay 9000 to Bo ")
    for digits, part in ((b"00", parts[6]), (b"77", parts[6]), (b"AB", other)):
        data = data.ljust(int.from_bytes(digits) - 1)
        if means != 6:
            places.setdefault(6, len(data) + 1)
        data += f"\n6 0 obj\n{part}\nendobj\n".encode()
    # The newer table has another object of the number 7, so that nobody looks for this one.
    count, older = 4000, len(data)
    index = " ".join(f"{means} 1" if at == 2500 else "1 1" for at in range(count))
    data += (f"7 0 obj\n<< /Type /XRef /W [0 2 0] /Index [{index}] /Size 8 /Root 1 0 R /Length {2 * count} >>\n"
             "stream\n").encode()
    ends = len(data) + 2 * count
    places[5] = len(data) + 1
    data = (data + f"\n5 0 obj\n{parts[5]}\nendobj\n".encode()).ljust(ends, b"%") + b"\nendstream\nendobj\n"
    rows = "".join(f"{number} 1\n{place:010} 00000 n \n" for number, place in places.items())
    return data + (f"xref\n0 1\n0000000000 65535 f \n{rows}trailer << /Size 8 /Root 1 0 R /{key} {older} >>\n"
                   f"startxref\n{len(data)}\n%%EOF\n").encode()


store("tabled", signed(tabled(), "anna"))
store("covering", signed(tabled(means=1), "anna"))
store("hybrid", signed(tabled(means=1, key="XRefStm"), "anna"))
store("rooted", signed(written(b"%PDF-1.7\n", document(), 7, "/Prev 0"), "anna"))
store("alone", written(b"%PDF-1.7\n", bare, 7, "/Prev 0"))
words = empty().replace("/Type /Sig", "/Type /Annot /Subtype /FreeText /DA (/F 14 Tf 0 g) /Rect [10 50 290 280] /F 4")
store("worded", signed(written(b"%PDF-1.7\n", {**document(page=PAGE.replace("[4 0 R]", "[4 0 R 5 0 R]")), 5: words}, 7),
                       "anna"))

clean = written(b"%PDF-1.7\n", bare, 7)
store("wide", clean.replace(b"/Size 7", b"/Size 9"))
store("vast", clean.replace(b"/Size 7", b"/Size 5000"))
store("endless", clean.replace(b"/Size 7", b"/Size 2147483647"))
store("roomy", clean.replace(b"/Size 7", b"/Size %d" % ((len(clean) + 2) // 3)))
store("short", clean.replace(b"/Size 7", b"/Size 6"))
store("hollow", written(b"%PDF-1.7\n", {**bare, 4: ""}, 7))
store("scanty", written(b"%PDF-1.7\n", {**bare, 2: "<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
                                       6: "<< /Length 15 >>\nstream\n0 0 90 90 re f \nendstream"}, 7))


def holding(name, catalog, page, *more):
    """Writes a document with these entries in its catalog and its page, and these objects from the number 7 on."""
    store(name, written(b"%PDF-1.7\n", {**bare, 1: f"<< /Type /Catalog /Pages 2 0 R {catalog} >>",
                                       3: bare[3].replace("/Contents", page + " /Contents"),
                                       **dict(enumerate(more, 7))}, 7 + len(more)))


box = "<< /Type /XObject /Subtype /Form /BBox [0 0 200 40] /Length 20 >>\nstream\n0 g 0 0 200 20 re f \nendstream"
holding("turning", "/OpenAction << /S /Hide /T 7 0 R /H false >>",
        "/Annots [7 0 R] /AA << /O << /S /URI /URI (a:) >> >>",
        "<< /Type /Annot /Subtype /Stamp /F 2 /Rect [20 190 220 230] /AP << /N 8 0 R >> >>", box)
holding("played", "", "/Annots [7 0 R 8 0 R]",
        "<< /Type /Annot /Subtype /Screen /F 4 /Rect [20 190 220 230] /AP << /N 9 0 R >> >>",
        "<< /Type /Annot /Subtype /Link /Rect [0 0 9 9] /A << /S /Launch /F (a.sh) >> >>", box)
holding("redrawn", "/AcroForm << /Fields [7 0 R] /DA (/F 12 Tf) /NeedAppearances true >>",
        "/Annots [7 0 R] /Resources << /XObject << /I 9 0 R >> >>",
        "<< /Type /Annot /Subtype /Widget /FT /Tx /T (Sum) /V (9000) /F 4 /Rect [20 190 220 230] /AP << /N 8 0 R >> >>",
        box, box.replace("/Length", "/Ref << /F (other.pdf) /Page 0 >> /Length"))
holding("listed", "/OpenAction << /S /GoTo /D [3 0 R /Fit] /Next [7 0 R] >>", "",
        "<< /S /URI /URI (http://example.org) >>")
holding("usual", "/OpenAction [3 0 R /Fit] /AcroForm << /Fields [10 0 R] >>", "/Annots [7 0 R 8 0 R 9 0 R 10 0 R]",
        "<< /Type /Annot /Subtype /Link /Rect [0 0 9 9] /A << /S /URI /URI (http://example.org) >> >>",
        "<< /Type /Annot /Subtype /Text /Rect [20 20 40 40] /Contents (Seen) /Popup 9 0 R >>",
        "<< /Type /Annot /Subtype /Popup /F 2 /Rect [50 20 90 40] /Parent 8 0 R >>",
        "<< /Type /Annot /Subtype /Widget /FT /Sig /T (Here) /F 2 /Rect [0 0 0 0] >>")
