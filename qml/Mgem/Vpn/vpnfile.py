# SPDX-License-Identifier: GPL-3.0-or-later
"""Reads the files that VPNs are handed over in, WireGuard's .conf and OpenVPN's .ovpn, which come from outside. What
NetworkManager can use is written anew for its import, and what is left out is told of, as its import drops much of it
without a word. Nothing here runs or connects to anything."""
import ipaddress
import os
import re

from keeping import Refused, read

# Bytes that a file and what it names may have, and letters in a line that is no part of a key.
MOST, MOST_LINE = 1_000_000, 2000
MOST_USERNAME = 255
# How the files that OpenVPN needs begin, and the names of the lines that say where they are.
PEM = re.compile(rb"-----BEGIN [A-Za-z0-9 ]+-----")
PARTS = ("ca", "cert", "key", "extra-certs", "tls-auth", "tls-crypt", "tls-crypt-v2", "secret", "crl-verify", "pkcs12")
# Lines that run a command, by the name they have in either kind of file.
COMMANDS = {"preup", "postup", "predown", "postdown", "up", "down", "ipchange", "route-up", "route-pre-down",
            "tls-verify", "auth-user-pass-verify", "client-connect", "client-disconnect", "learn-address", "plugin",
            "iproute", "dns-updown"}
# WireGuard's lines that are used, by section, and one that concerns wg-quick alone.
INTERFACE = {"privatekey", "listenport", "address", "dns", "mtu"}
PEER = {"publickey", "presharedkey", "allowedips", "endpoint", "persistentkeepalive"}
IDLE = {"saveconfig"}
# OpenVPN's lines that NetworkManager's import understands.
USED = {"client", "dev", "dev-type", "proto", "mssfix", "mtu-disc", "ns-cert-type", "tun-mtu", "connect-timeout",
        "server-poll-timeout", "fragment", "allow-compression", "comp-lzo", "compress", "float", "reneg-sec",
        "max-routes", "http-proxy", "http-proxy-retry", "socks-proxy", "socks-proxy-retry", "remote", "remote-random",
        "remote-random-hostname", "allow-pull-fqdn", "tun-ipv6", "push-peer-info", "port", "rport", "ping", "ping-exit",
        "ping-restart", "keepalive", "tls-version-min", "tls-version-max", "cipher", "data-ciphers",
        "data-ciphers-fallback", "tls-cipher", "auth", "keysize", "tls-remote", "verify-x509-name", "remote-cert-tls",
        "ifconfig", "route", "key-direction"}
# Those that change nothing here, or that NetworkManager does in its own way.
QUIET = {"tls-client", "pull", "nobind", "persist-key", "persist-tun", "resolv-retry", "verb", "mute", "user", "group",
         "script-security", "auth-nocache", "auth-retry", "mute-replay-warnings", "explicit-exit-notify",
         "redirect-gateway", "topology", "sndbuf", "rcvbuf", "fast-io", "route-method", "route-delay",
         "block-outside-dns", "register-dns", "ignore-unknown-option"}
# Others that are known by name, so that they can be told of. Any other word can be a part of a key.
KNOWN = {"table", "fwmark", "jc", "jmin", "jmax", "s1", "s2", "h1", "h2", "h3", "h4", "askpass", "auth-gen-token",
         "auth-token", "bind", "capath", "cd", "chroot", "daemon", "dhcp-option", "disable-dco", "echo", "engine",
         "group", "hand-window", "ifconfig-ipv6", "inactive", "link-mtu", "local", "log", "log-append", "lport",
         "management", "management-client", "management-hold", "management-query-passwords", "mark", "mode",
         "multihome", "pkcs11-id", "pkcs11-providers", "providers", "redirect-private", "replay-window",
         "route-gateway", "route-ipv6", "route-metric", "route-noexec", "route-nopull", "server", "setenv",
         "setenv-safe", "static-challenge", "status", "syslog", "tls-cert-profile", "tls-ciphersuites", "tls-groups",
         "tls-timeout", "tmp-dir", "tran-window", "tun-mtu-extra", "win-sys", "windows-driver", "writepid",
         "x509-username-field"}
# How many lines and networks one file may have for NetworkManager, which takes long over many.
MOST_USED = 2000
SAYABLE = COMMANDS | KNOWN | USED | QUIET | IDLE | INTERFACE | PEER | {*PARTS, "auth-user-pass", "connection"}
# How many words of a line are used, where more would name a file of passwords.
WORDS = {"http-proxy": 2, "socks-proxy": 2}


class Found:
    """What a file has: the "lines" that NetworkManager is to import, and the "parts" that have to be files of their
    own, bytes by name. "left" has what was left out: names of lines that run "commands", and of "others". "username" is
    the name at the server, where it is known."""

    def __init__(self, kind):
        self.kind, self.lines, self.parts, self.username = kind, [], {}, ""
        self.left = {"commands": [], "others": []}

    def drop(self, name):
        """Notes that a line was left out, by "?" when its name is not known: a part of a key can stand there."""
        known = name.lower()
        name = name if known in SAYABLE else "?"
        names = self.left["commands" if known in COMMANDS else "others"]
        if name not in names:
            names.append(name)

    def take(self, name, data):
        """Takes in the bytes of a part, which have to look like what it is."""
        if name != "pkcs12" and not PEM.search(data):
            raise Refused("part", part=name)
        self.parts[name] = data

    def text(self, paths):
        """Returns what is to be imported, with the paths of the parts, by name."""
        if len(self.lines) > MOST_USED:
            raise Refused("large")
        return "\n".join([*self.lines, *(f"{name} {quoted(path)}" for name, path in paths.items())]) + "\n"


def taken(path):
    """Reads a file from outside and returns what it has, as a Found."""
    text = decoded(small(path))
    if re.search(r"(?im)^[ \t]*\[interface\]", text):
        return wireguard(text)
    if re.search(r"(?m)^[ \t]*(remote|client|<ca>|<connection>)(\s|$)", text):
        return openvpn(text, os.path.dirname(path))
    raise Refused("unknown")


def small(path):
    """Returns the bytes of a file, unless it is too large for what it is to be."""
    data = read(path)
    if len(data) > MOST:
        raise Refused("large")
    return data


def decoded(data):
    """Returns the bytes of a file as text. One with characters that no such file has is refused."""
    try:
        text = data.decode("utf-8-sig")
    except UnicodeDecodeError as error:
        raise Refused("garbled") from error
    text = text.replace("\r\n", "\n")
    if re.search(r"[^\n\t\x20-\x7e\xa0-\U0010ffff]", text) or any(len(line) > MOST_LINE for line in text.split("\n")):
        raise Refused("garbled")
    return text


def wireguard(text):
    """Reads the text of a file for WireGuard."""
    found, section = Found("wireguard"), None
    # What each peer is for, which can be on several lines, by the place of the first.
    networks, place = {}, None
    for number, line in enumerate(text.split("\n"), 1):
        line = line.split("#")[0].strip()
        if not line:
            continue
        if line.lower() in ("[interface]", "[peer]"):
            section, place = INTERFACE if line.lower() == "[interface]" else PEER, None
            found.lines.append(line)
            continue
        name, _, value = (part.strip() for part in line.partition("="))
        if section is None or not value:
            raise Refused("line", line=number)
        if name.lower() == "allowedips" and section is PEER:
            if place is None:
                place = len(found.lines)
                found.lines.append("")
            try:
                networks.setdefault(place, []).extend(
                    ipaddress.ip_network(one.strip(), strict=False) for one in value.split(",") if one.strip())
            except ValueError as error:
                raise Refused("line", line=number) from error
        elif name.lower() in section or name.lower() == "table" and value.lower() == "off":
            found.lines.append(f"{name} = {value}")
        elif name.lower() not in IDLE:
            found.drop(name)
    if sum(map(len, networks.values())) > MOST_USED:
        raise Refused("large")
    for place, those in networks.items():
        found.lines[place] = f"AllowedIPs = {', '.join(map(str, joined(those)))}"
    return found


def joined(networks):
    """Returns the networks of a peer with the two halves of all addresses as one, which some files have them in.
    NetworkManager lays a default route right, and halves so that WireGuard's own packets go into the tunnel."""
    for version in (4, 6):
        whole = list(ipaddress.collapse_addresses(one for one in networks if one.version == version))
        if whole and whole[0].prefixlen == 0:
            networks = [one for one in networks if one.version != version] + whole
    return networks


def words(line):
    """Returns the words of a line of OpenVPN's, which can be in quotes, up to a remark."""
    found = []
    for blank, double, single, bare in re.findall(
            r"""(\s+)|"((?:[^"\\]|\\.)*)"|'([^']*)'|((?:[^\s"'\\]|\\.)+)|.""", line):
        if bare[:1] in ("#", ";") and bare:
            break
        if double or single or bare:
            found.append(single or re.sub(r"\\(.)", r"\1", double or bare))
    return found


def quoted(word):
    """Returns a word as OpenVPN reads it back."""
    return '"' + re.sub(r'(["\\])', r"\\\1", word) + '"'


def username(text):
    """Returns the name that a person has at a server, just as it was typed but for the spaces around it."""
    text = text.strip()
    if not text.isprintable() or not 0 < len(text) <= MOST_USERNAME:
        raise Refused("field", part="username")
    return text


def openvpn(text, folder):
    """Reads the text of a file for OpenVPN, and the files in its folder that it names."""
    found, lines = Found("openvpn"), enumerate(text.split("\n"), 1)
    for number, line in lines:
        # In capitals too, as what is inside would be read as lines else.
        block = re.fullmatch(r"<([a-z0-9-]+)>", line.strip().lower())
        if block:
            inside = []
            for _, one in lines:
                if one.strip().lower() == f"</{block[1]}>":
                    break
                inside.append(one)
            else:
                raise Refused("line", line=number)
            part(found, block[1], inside)
            continue
        name, *given = words(line) or [""]
        name = name.removeprefix("--")
        if name in PARTS:
            if given and given[0] != "[inline]":
                found.take(name, beside(folder, given[0]))
            if name in ("tls-auth", "secret") and given[1:] and given[1] in ("0", "1"):
                found.lines.append(f"key-direction {given[1]}")
        elif name == "auth-user-pass":
            # A file for it could be any file of the person's, and would be sent to the server.
            found.lines.append(name)
        elif name in USED:
            found.lines.append(" ".join([name, *map(quoted, given[:WORDS.get(name)])]))
        elif name and name not in QUIET:
            found.drop(name)
    return found


def part(found, name, inside):
    """Takes in what stands between two marks in a file for OpenVPN."""
    if name == "connection":
        given = [words(line) for line in inside]
        proto = next((one[1] for one in given if one[:1] == ["proto"] and one[1:]), None)
        for one in given:
            if one[:1] == ["remote"]:
                # A server with a port and no protocol has that of its block.
                own = [proto] if proto and len(one) == 3 else []
                found.lines.append(" ".join(["remote", *map(quoted, one[1:] + own)]))
    elif name == "auth-user-pass":
        found.lines.append(name)
        found.drop(name)
    elif name in PARTS and name != "pkcs12":
        found.take(name, "\n".join([*inside, ""]).encode())
    else:
        found.drop(name)


def beside(folder, name):
    """Returns the bytes of a file that another one names. It has to lie in the folder of that one, or below it: a file
    from outside could name any other, such as a key of SSH. That may lie below too, in a folder that is hidden."""
    path, top = os.path.realpath(os.path.join(folder, name)), os.path.realpath(folder)
    if os.path.commonpath([path, top]) != top or "/." in path.removeprefix(top):
        raise Refused("elsewhere", part=os.path.basename(name))
    try:
        return small(path)
    except Refused as refused:
        raise Refused("missing" if str(refused) == "unread" else str(refused), part=os.path.basename(name)) from refused
