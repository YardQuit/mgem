# SPDX-License-Identifier: GPL-3.0-or-later
"""Makes what a file for a VPN would have of what was typed in the window, so that a VPN that is made here goes the way
of one that is taken in. A field that is wrong is refused as "field", with its name as the "part"."""
import ipaddress
import re

from keeping import Refused
from vpnfile import Found, quoted, small, username, wireguard as read_wireguard

KEY = re.compile(r"[A-Za-z0-9+/]{42}[AEIMQUYcgkosw048]=")
HOST = re.compile(r"[A-Za-z0-9]([A-Za-z0-9.-]{0,251}[A-Za-z0-9])?")
ENDPOINT = re.compile(r"(\[[^\]]+\]|[^:\[\]]+)(?::([0-9]+))?")
# Which files each way to log in wants.
FILES = {"certificate": ("ca", "cert", "key"), "password": ("ca",), "both": ("ca", "cert", "key")}
GUARDS = ("tls-crypt", "tls-crypt-v2", "tls-auth")


def listed(field, text, read):
    """Returns the parts of a text with commas or spaces between, each as "read" gives it back."""
    try:
        return ", ".join(str(read(one)) for one in re.split(r"[\s,]+", text.strip()) if one)
    except ValueError as error:
        raise Refused("field", part=field) from error


def network(text):
    """Returns the network that an address with its size is in."""
    return ipaddress.ip_network(text, strict=False)


def matched(field, text, form):
    """Returns the match of a text without the spaces around it, if it has the form."""
    match = form.fullmatch(text.strip())
    if not match:
        raise Refused("field", part=field)
    return match


def number(field, text, most):
    """Returns a text that is a number from 1 to "most"."""
    text = text.strip()
    if not re.fullmatch(r"[0-9]{1,5}", text) or not 1 <= int(text) <= most:
        raise Refused("field", part=field)
    return str(int(text))


def host(field, text):
    """Returns the name or address of a server, an address for IPv6 without brackets."""
    text = text.strip()
    try:
        return str(ipaddress.ip_address(text.strip("[]")))
    except ValueError:
        return matched(field, text, HOST)[0]


def wireguard(secret, given):
    """Returns the Found for WireGuard. "secret" is the key of this computer, and "given" what was typed: "address",
    "public", "endpoint" and "allowed", and "dns", "shared" and "keepalive", which can be empty."""
    for field in ("address", "allowed"):
        if not given[field].strip():
            raise Refused("field", part=field)
    # An address for IPv6 has brackets here, as else its end could be the port.
    server, port = matched("endpoint", given["endpoint"], ENDPOINT).groups(default="51820")
    server, port = host("endpoint", server), number("endpoint", port, 65535)
    lines = ["[Interface]", f"PrivateKey = {secret}",
             f"Address = {listed('address', given['address'], ipaddress.ip_interface)}"]
    if given["dns"].strip():
        lines.append(f"DNS = {listed('dns', given['dns'], ipaddress.ip_address)}")
    lines += ["[Peer]", f"PublicKey = {matched('public', given['public'], KEY)[0]}",
              f"Endpoint = {f'[{server}]' if ':' in server else server}:{port}",
              f"AllowedIPs = {listed('allowed', given['allowed'], network)}"]
    if given["shared"].strip():
        lines.append(f"PresharedKey = {matched('shared', given['shared'], KEY)[0]}")
    if given["keepalive"].strip():
        lines.append(f"PersistentKeepalive = {number('keepalive', given['keepalive'], 65535)}")
    return read_wireguard("\n".join(lines))


def openvpn(given):
    """Returns the Found for OpenVPN. "given" has the "server", the "port", the "protocol", "udp" or "tcp", and the
    "login", "certificate", "password" or "both"; the paths of the files "ca", "cert" and "key", of which a password
    alone wants the first; "username"; and the path of a "guard", which can be empty, with its "guardkind"."""
    if given["login"] not in FILES or given["protocol"] not in ("udp", "tcp") or given["guardkind"] not in GUARDS:
        raise Refused("field", part="login")
    found = Found("openvpn")
    found.lines = ["client", "dev tun", "remote-cert-tls server", " ".join([
        "remote", quoted(host("server", given["server"])), number("port", given["port"], 65535), given["protocol"]])]
    parts = {name: name for name in FILES[given["login"]]}
    if given["guard"]:
        parts["guard"] = given["guardkind"]
        if given["guardkind"] == "tls-auth":
            found.lines.append("key-direction 1")
    for field, name in parts.items():
        try:
            found.take(name, small(given[field]))
        except Refused as refused:
            raise Refused("field", part=field) from refused
    if given["login"] != "certificate":
        found.lines.append("auth-user-pass")
        found.username = username(given["username"])
    return found
