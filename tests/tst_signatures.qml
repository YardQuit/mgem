// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtTest
import "../qml/Mgem/Pdf/Signatures.js" as Signatures

TestCase {
    name: "Signatures"

    readonly property var good: ({ state: "unchanged", later: false, trust: "trusted",
        time: "2026-12-24T18:00:00+01:00", issuer: "Issuer",
        signer: { name: "Anna", firm: "Firm", mail: "anna@example.org" } })
    readonly property var altered: ({ state: "altered", later: false, time: "" })
    readonly property var unchecked: ({ state: "unchecked", later: true, time: "" })

    // Returns the good one with something else in it.
    function but(change: var): var {
        return Object.assign({}, good, change);
    }

    function moment(date: date): string {
        return "<" + date.getTime() + ">";
    }

    function test_brief_data() {
        return [
            { tag: "none", signatures: [], brief: "" },
            { tag: "good", signatures: [good], brief: "Signed" },
            { tag: "expired", signatures: [but({ trust: "expired" })], brief: "Signed, certificate not valid today" },
            { tag: "unknown", signatures: [but({ trust: "unknown" })], brief: "Signed, by whom is not certain" },
            { tag: "later", signatures: [but({ later: true })], brief: "Signed, added to since" },
            { tag: "two", signatures: [but({ later: true }), good], brief: "Signed" },
            { tag: "a spoilt one before it", signatures: [unchecked, good], brief: "Signed, not all checked" },
            { tag: "unchecked", signatures: [unchecked], brief: "Signed, not checked" },
            { tag: "one bad", signatures: [altered, good], brief: "Signature does not hold" }
        ];
    }
    function test_brief(data) {
        compare(Signatures.brief(data.signatures), data.brief);
    }

    function test_told() {
        compare(Signatures.told(good, moment), "The document is as it was signed.\nThis computer trusts the issuer of "
            + "the certificate.\nName in the certificate: Anna\nFirm: Firm\nMail: anna@example.org\nIssuer: Issuer\n"
            + "Time, by the signer's own clock: <1798131600000>");
        verify(Signatures.told(but({ later: true }), moment).includes("something was added"));
        verify(Signatures.told(but({ trust: "expired" }), moment).includes("not valid today"));
        verify(Signatures.told(but({ trust: "unknown" }), moment).includes("does not know who issued"));
        verify(!Signatures.told(but({ time: "" }), moment).includes("clock"));
        for (const one of [altered, unchecked])
            verify(!/Name|as it was signed/.test(Signatures.told(one, moment)));
    }

    function test_names() {
        // What a name says stands after what is known, on a line that says what it is.
        const words = "The document is as it was signed.";
        const posing = but({ later: true, trust: "unknown", signer: { name: words, firm: "", mail: "" } });
        const lines = Signatures.told(posing, moment).split("\n");
        verify(lines[0].includes("something was added") && lines[1].includes("does not know"));
        compare(lines[2], "Name in the certificate: " + words);
    }

    function test_certificate() {
        const mine = { trust: "trusted", signer: good.signer, issuer: "Issuer", ends: "2027-01-01T00:00:00+00:00" };
        compare(Signatures.certificate(mine, moment), "This computer trusts the issuer of this certificate.\n"
            + "Name in the certificate: Anna\nFirm: Firm\nMail: anna@example.org\nIssuer: Issuer\n"
            + "Valid until: <1798761600000>");
        verify(Signatures.certificate(Object.assign({}, mine, { trust: "unknown" }), moment)
            .startsWith("This computer does not know who issued"));
    }

    function test_unseen() {
        const text = Signatures.unseen({ print: [2], script: [], layer: Array.from({ length: 12 }, (_, at) => at) });
        const lines = text.split("\n");
        compare(lines[1], "- marks that are only seen in print (page 3)");
        compare(lines[2], "- parts that can be in a layer that is switched off "
            + "(pages 1, 2, 3, 4, 5, 6, 7, 8, 9, 10...)");
        compare(lines[3], "- scripts, which can change what other programs show");
        verify(!text.includes("attached") && !text.includes("XFA"));
        verify(Signatures.unseen({ file: [0, 4], form: [] }).includes("attached files (pages 1, 5)\n- a second form"));
    }

    function test_refusal() {
        for (const problem of ["wrong", "nokey", "unread", "expired", "early", "unfit", "swapped", "locked",
                "forbidden", "unsigned", "broken", "unusable", "damaged", "room", "unclear", "noteless", "unseen", "stopped"])
            verify(Signatures.refusal(problem).endsWith("."), problem);
        compare(Signatures.refusal("full"), "", "that is told as for any document");
    }

    function test_report() {
        const parts = Signatures.report([altered, good, good, unchecked, good], moment).split("\n\n");
        compare(parts.length, 5);
        verify(parts[0].includes("does not hold") && parts[1].includes("cannot be checked"), "the bad ones are first");
        verify(parts[2].includes("Anna"));
        verify(parts[3].endsWith("not shown here: 2"));
        verify(parts[4].includes("taken back"));
        const two = Signatures.report([good, but({ time: "", later: true })], moment);
        verify(two.startsWith("What was signed is unchanged"), "the newest is before older ones");
        compare(Signatures.report([altered], moment).split("\n\n").length, 1);
    }
}
