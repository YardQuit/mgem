# SPDX-License-Identifier: GPL-3.0-or-later
"""What gpg tells of keys in a listing for programs, as its file DETAILS describes it, and what that means for the
person: when a key ends for its uses, which parts are to be renewed, and what can be done with it."""
import re
import time

from keeping import MOST_NAME, ending, shortened, typed

# How long a key holds, as gpg reads it and in seconds.
TERM, TERM_SECONDS = "2y", 2 * 365 * 86400
# Names that are told of, and of those that would come or go.
MOST_NAMES, MOST_CHANGED = 20, 3
FINGERPRINT = re.compile(r"[0-9A-F]{40}|[0-9A-F]{64}")
TRUSTED = ("f", "u")
USES = {"s": "sign", "e": "encrypt", "a": "login", "c": "certify"}
MAKES = {"1": "RSA", "16": "Elgamal", "17": "DSA", "20": "Elgamal"}


def field(text):
    """Returns a field of a listing, in which gpg writes some bytes as numbers."""
    return re.sub(rb"\\x([0-9a-fA-F]{2})", lambda found: bytes([int(found[1], 16)]), text).decode(errors="replace")


class Key:
    """A key with all of its parts, from the lines about it in a listing of gpg."""

    def __init__(self, private):
        self.private, self.parts, self.names, self.ultimate = private, [], [], False

    def add(self, fields):
        """Takes in one more line of the listing, as fields."""
        kind = fields[0]
        if kind in ("pub", "sec"):
            self.ultimate = fields[8] == "u"
        if kind in ("pub", "sec", "sub", "ssb"):
            token = fields[14] if len(fields) > 14 else ""
            self.parts.append({
                "good": not set(fields[1]) & set("rid"), "state": fields[1][:1], "bits": fields[2], "make": fields[3],
                "begins": int(fields[5] or 0), "ends": int(fields[6]) if fields[6] else None,
                "uses": {USES[letter] for letter in fields[11] if letter in USES},
                "held": token == "+", "card": token not in ("", "+", "#"),
                "curve": fields[16] if len(fields) > 16 else "", "print": "", "grip": ""})
        elif kind == "fpr" and not self.parts[-1]["print"]:
            self.parts[-1]["print"] = fields[9]
        elif kind == "grp":
            self.parts[-1]["grip"] = fields[9]
        elif kind == "uid":
            self.names.append((fields[1][:1], fields[9]))

    @property
    def id(self):
        """The whole fingerprint of the key."""
        return self.parts[0]["print"]

    @property
    def good(self):
        """The parts that were not taken back."""
        return [part for part in self.parts if part["good"]]

    @property
    def secret(self):
        """Where the secret part is, as the answers tell it."""
        if all(part["held"] for part in self.good or self.parts):
            return "here"
        if any(part["card"] for part in self.parts):
            return "card"
        return "part" if any(part["held"] for part in self.parts) else "none"

    def grips(self):
        """Returns the numbers of its secret parts that are here or on a card."""
        return {part["grip"] for part in self.parts if part["held"] or part["card"]}

    @property
    def own(self):
        """Whether it is the person's. That a secret part of it is here does not say so: gpg finds those by their
        numbers alone, and anybody can put a part of somebody's public key under a key of their own. gpg gives ultimate
        trust to the keys it makes here, and to others when the person says so."""
        return self.ultimate and self.secret != "none"

    @property
    def certifies(self):
        """Whether it can be changed here, and can vouch for others."""
        return self.parts[0]["good"] and (self.parts[0]["held"] or self.parts[0]["card"])

    def latest(self, use):
        """Returns the part that serves a use for the longest time, or None."""
        return max((part for part in self.good if use in part["uses"]), default=None,
                   key=lambda part: (part["ends"] is None, part["ends"] or 0))

    def vouches(self):
        """Returns whether others are trusted when this key has signed them."""
        ends = self.parts[0]["ends"]
        return self.certifies and self.own and (ends is None or ends > time.time())

    def ends(self):
        """Returns when the first of its uses ends, or None when none does. A part that has a later one beside it for
        the same use does not count."""
        serving = [self.parts[0], *filter(None, (self.latest(use) for use in USES.values()))]
        return min((part["ends"] for part in serving if part["ends"] is not None), default=None)

    def renewable(self):
        """Returns the parts that end before a new term would: those in use, and the one that ended last where a use has
        no other."""
        now = time.time()
        serving = [self.latest(use) for use in USES.values()]
        return [part for part in self.good if part["ends"] is not None and part["ends"] < now + TERM_SECONDS
                and (part is self.parts[0] or part["ends"] > now or part in serving)]

    def comparable(self):
        """Returns whether all names it goes by are told of, and whole. Trust is for every one of them."""
        names = [text for state, text in self.names if state != "r"]
        return len(names) <= MOST_NAMES and all(len(text) <= MOST_NAME for text in names)

    def described(self):
        """Returns what the answers tell of a key, without what can be done with it."""
        # A key is shown by a name that is trusted, as anything can stand in the others.
        names = sorted(self.names, key=lambda name: (name[0] not in TRUSTED, name[0] == "r")) or [("", "")]
        found = re.fullmatch(r"(.*?)\s*<([^<>]*)>\s*", names[0][1], re.DOTALL)
        name, address = found.groups() if found else (names[0][1], "")
        name, address = (name, address) if name else (address, "")
        first = self.parts[0]
        spaced = " ".join(re.findall(".{4}", self.id))
        return {
            "kind": "gpg", "id": self.id, "name": shortened(name), "address": shortened(address),
            "others": [{"name": shortened(text), "trusted": state in TRUSTED} for state, text in names[1:MOST_NAMES]],
            "unnamed": max(0, len(names) - MOST_NAMES), "comparable": self.comparable(), "own": self.own,
            "uses": [use for use in ("sign", "encrypt", "login", "certify")
                     if any(use in part["uses"] for part in self.good)],
            "begins": first["begins"], "ends": self.ends(), "secret": self.secret, "fingerprint": spaced,
            "make": first["curve"].capitalize() or f"{MAKES.get(first['make'], '')} {first['bits']}".strip(),
            "state": "revoked" if first["state"] == "r" else "good" if first["good"] else "unusable",
            "trusted": names[0][0] in TRUSTED, "typed": typed(name, self.id),
            "end": ending(self.id)}

    def actions(self, vouching, revocable):
        """Returns what can be done with it, by whether there is a key that can vouch for others, and whether there is a
        certificate that takes this one back."""
        own, good, unsaid = self.own, self.parts[0]["good"], self.secret != "none" and not self.own
        ended = self.parts[0]["ends"] is not None and self.parts[0]["ends"] < time.time()
        possible = {
            "own": unsaid,
            "renew": own and self.certifies and self.renewable(),
            "send": own,
            "trust": self.secret == "none" and good and not ended and vouching and self.comparable()
            and any(state not in (*TRUSTED, "r") for state, _ in self.names),
            "export": True,
            "password": own and self.secret != "card",
            "backup": own and self.secret == "here",
            "revocation": own and good and revocable,
            "delete": True}
        return [action for action, can in possible.items() if can]


def changes(before, after):
    """Returns what became of a key when something was taken in, as an answer tells it, or None for nothing."""
    had, has = ({part["print"]: part["good"] for part in key.parts} for key in (before, after))
    def named(names):
        return {"count": len(names), "some": [shortened(name) for name in names[:MOST_CHANGED]]} if names else None

    called, calls = ({text: state != "r" for state, text in key.names} for key in (before, after))
    if before.parts[0]["state"] != "r" and after.parts[0]["state"] == "r":
        return {"revoked": True}
    told = {
        "lost": sum(good and not has.get(one, True) for one, good in had.items()),
        "added": len(has.keys() - had.keys()),
        "ends": [after.ends()] if after.ends() != before.ends() else [],
        "names": named([name for name in calls if name not in called]),
        "dropped": named([name for name, good in called.items() if good and not calls.get(name, True)])
    }
    return {what: value for what, value in told.items() if value} or None


def listed(output):
    """Returns the keys in a listing of gpg, and the fingerprints of those that have signed a certificate in it that
    takes back a key."""
    keys, revoked = [], []
    for line in output.split(b"\n"):
        fields = [field(one) for one in line.split(b":")]
        if fields[0] in ("pub", "sec"):
            keys.append(Key(fields[0] == "sec"))
        elif fields[0] == "rvs" and len(fields) > 12 and FINGERPRINT.fullmatch(fields[12]):
            revoked.append(fields[12])
        if keys and len(fields) > 9:
            keys[-1].add(fields)
    return [key for key in keys if FINGERPRINT.fullmatch(key.id)], revoked
