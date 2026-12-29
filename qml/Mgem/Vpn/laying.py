# SPDX-License-Identifier: GPL-3.0-or-later
"""How a VPN's connection in NetworkManager says what goes into it: everything or certain networks, and whether the
encrypted packets of Tailscale do too. All of it is in the connection, so it is gone when that is down.

A VPN that carries everything has its routes in a table of its own. NetworkManager does so for WireGuard, with the mark
of WireGuard's own packets as the number, and for OpenVPN it puts the way to the server there too. Rules send everything
to that table but what is for private addresses that main has a way for, which is the network that the computer is on.
Main is not asked for other addresses, as that network can put ways for them there by DHCP. What the table has no way
for is stopped, such as IPv6 in a VPN without it. A WireGuard VPN for IPv6 alone leaves IPv4 where it was.

The network could also claim the private address of the VPN's server for names. So before main is asked, a rule sends
what is for that into the table. Only the server of an OpenVPN knows which address that is: there the table is asked
first for the smaller networks that it has a way for, as the address is as good as always in one of them.

Tailscale has rules at 5210 and after, which send its marked packets out by main. To have them inside, the same rules
stand before those, for the mark, and for IPv4 and IPv6 in any case."""
import ipaddress
import random
import re
import socket

import gi

gi.require_version("NM", "1.0")
from gi.repository import NM  # noqa: E402

# Below 0x10000, so that no mark is taken for one of Tailscale's, which has its own in the bits above.
TABLES = range(52000, 62000)
MARK = "fwmark 0x80000/0xff0000"
# Private addresses, where the network that the computer is on has its own.
NEAR = {socket.AF_INET: ("10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16", "169.254.0.0/16"),
        socket.AF_INET6: ("fc00::/7", "fe80::/10")}
# The first of the priorities, in the order of what they are for: the VPN's own addresses and its server, what is near,
# what goes into the table, what may go past it, and what is stopped. The second ones come after Tailscale's rules and
# before those that NetworkManager makes for WireGuard, from 30000 on, which ask main.
TAILSCALE, REST = 5180, 29000
INTO, STOPPED = 2, 4
OURS = {first + step for first in (TAILSCALE, REST) for step in range(STOPPED + 1)}
# The networks that OpenVPN's table is not asked for before main are as large as this or larger. A server that hands out
# all private addresses would take the LAN otherwise.
LARGE = {socket.AF_INET: 16, socket.AF_INET6: 48}
# NetworkManager looks up the way to an OpenVPN server past the VPN, as root on this computer, and the VPN is dead when
# that has no answer. For IPv4 it asks as if for UDP, which is let past the rule that stops all.
ASKED = "iif lo ipproto 17 uidrange 0-0"
# For IPv6 it asks for no protocol, so each one is stopped by itself: ICMP, IP in IP, TCP, UDP, DCCP, IPv6 in IP, GRE,
# ESP, AH, ICMPv6, SCTP and UDP-Lite.
CARRIED = [f" ipproto {one}" for one in (1, 4, 6, 17, 33, 41, 47, 50, 51, 58, 132, 136)]
# A person's choice of Tailscale outside, for as long as the rules do not say it.
CHOICE = "mgem.tailscale"
# Below zero, so that no other connection's server for names is asked.
NAMES_FIRST = -50
OPENVPN = "org.freedesktop.NetworkManager.openvpn"


def kind(connection):
    """Returns "wireguard", "openvpn", "other" for a VPN of another kind, or None for what is no VPN."""
    if connection.is_type("wireguard"):
        return "wireguard"
    if not connection.is_type("vpn"):
        return None
    return "openvpn" if connection.get_setting_vpn().get_service_type() == OPENVPN else "other"


def families(connection):
    """Returns the settings for IPv4 and IPv6, each with its number and the word for all its addresses."""
    return ((connection.get_setting_ip4_config(), socket.AF_INET, "0.0.0.0/0"),
            (connection.get_setting_ip6_config(), socket.AF_INET6, "::/0"))


def peers(connection):
    """Returns the peers of a WireGuard connection."""
    setting = connection.get_setting_by_name("wireguard")
    return [setting.get_peer(index) for index in range(setting.get_peers_len())]


def whole(connection):
    """Returns for IPv4 and IPv6 whether a VPN carries everything. Of an OpenVPN it is only known what it is let to."""
    if kind(connection) != "wireguard":
        return tuple(not setting.get_never_default() for setting, _, _ in families(connection))
    if not connection.get_setting_by_name("wireguard").get_peer_routes():
        return False, False
    allowed = {peer.get_allowed_ip(index, None) for peer in peers(connection)
               for index in range(peer.get_allowed_ips_len())}
    return tuple(everything in allowed and not setting.get_never_default()
                 for setting, _, everything in families(connection))


def priorities(setting):
    """Returns the priorities of the rules that a connection has for IPv4 or IPv6."""
    return {setting.get_routing_rule(index).get_priority() for index in range(setting.get_num_routing_rules())}


def stops(connection):
    """Returns for IPv4 and IPv6 whether what a VPN has no way for, if there is any, is stopped and does not go past."""
    return tuple(REST + INTO in priorities(setting) for setting, _, _ in families(connection))


def inside(connection):
    """Returns whether Tailscale's packets go into a VPN that carries everything, or would if it did."""
    found = priorities(connection.get_setting_ip4_config())
    if TAILSCALE + INTO in found:
        return True
    choice = connection.get_setting_by_name("user")
    if choice and choice.get_data(CHOICE):
        return False
    # In main, where another program leaves it, the way of OpenVPN is Tailscale's too.
    return kind(connection) == "openvpn" or not any(whole(connection))


def table(connection, others):
    """Returns the number of the table that a connection has of its own, or a new one that none of the others has."""
    def number(one):
        if kind(one) == "wireguard":
            return one.get_setting_by_name("wireguard").get_fwmark()
        setting = one.get_setting_ip4_config()
        return setting.get_route_table() if setting else 0

    own, taken = number(connection), {number(one) for one in others}
    return own if own in TABLES else random.choice([one for one in TABLES if one not in taken])


def address(text):
    """Returns the address that a text is, which can have a port, or None for a name."""
    host = re.fullmatch(r"\[(.*)\](?::\d+)?|([^:]*):\d+|(.*)", text)
    try:
        return ipaddress.ip_address(next(part for part in host.groups() if part is not None))
    except ValueError:
        return None


def endpoints(connection):
    """Returns the addresses of the servers of a WireGuard VPN, None for one that has a name."""
    return [address(peer.get_endpoint()) for peer in peers(connection) if peer.get_endpoint()]


def own(connection, setting, family, number):
    """Returns the ends of the rules, for IPv4 or IPv6, by which the VPN's own addresses are found in its table before
    those of the network that the computer is on."""
    if kind(connection) != "wireguard":
        return [f"table {number} suppress_prefixlength {LARGE[family]}"]
    servers = [address(setting.get_dns(index)) for index in range(setting.get_num_dns())]
    return [f"to {one} table {number}" for one in servers if one and not one.is_global
            and one not in endpoints(connection)]


def rules(first, before, near, whose, number, stopped=("",)):
    """Returns the texts of the rules, from the priority "first", by which packets go into a table or nowhere. "before"
    are whole rules that come first, "near" says which packets stay on the network that the computer is on, each a rule
    of its own, and "whose" which ones are meant. Of these the "stopped" go nowhere when the table has no way for
    them."""
    return [*(f"priority {first} {one}" for one in before),
            *(f"priority {first + 1} {one} table 254 suppress_prefixlength 0" for one in near),
            f"priority {first + INTO} {whose} table {number}",
            *(f"priority {first + STOPPED} {whose}{one} type unreachable" for one in stopped)]


def lay(connection, everything, tailscale, others):
    """Changes a connection to carry everything or not, which of a WireGuard VPN its peers say, and to have Tailscale
    inside or not. "others" are the connections whose tables it must not take."""
    wireguard = kind(connection) == "wireguard"
    if wireguard:
        everything = any(whole(connection))
    number = table(connection, others) if everything else 0
    if wireguard:
        connection.get_setting_by_name("wireguard").set_property("fwmark", number)
    for carried, (setting, family, all_) in zip(whole(connection), families(connection)):
        for index in reversed(range(setting.get_num_routing_rules())):
            if setting.get_routing_rule(index).get_priority() in OURS:
                setting.remove_routing_rule(index)
        if not wireguard:
            setting.set_property("never-default", not everything)
            setting.set_property("route-table", number)
        if everything or setting.get_dns_priority() == NAMES_FIRST:
            setting.set_property("dns-priority", NAMES_FIRST if everything else 0)
        near, texts = [f"from {all_} to {network}" for network in NEAR[family]], []
        first = own(connection, setting, family, number) if everything and (carried or not wireguard) else []
        if everything and tailscale:
            texts += rules(TAILSCALE, [f"from {all_} {MARK} {one}" for one in first],
                           [f"{one} {MARK}" for one in near], f"from {all_} {MARK}", number)
        first = [f"from {all_} {one}" for one in first]
        if everything and wireguard and (carried or family == socket.AF_INET6):
            if family == socket.AF_INET6:
                # A strict firewall looks whether an answer came by the way that leads to its sender. It asks without
                # the mark and as root, and would find the VPN. For IPv4 NetworkManager sees to that itself.
                first += [f"from {all_} to {one} uidrange 0-0 table 254" for one in endpoints(connection)
                          if one and one.version == 6]
            # WireGuard's own packets have the number as their mark. Nothing is stopped that need not be: its very first
            # packet can come before that mark, and the next only seconds later.
            texts += rules(REST, first, near, f"not from {all_} fwmark {number}", number, () if carried else ("",))
        elif everything and not wireguard:
            texts += rules(REST, first, near, f"from {all_}", number,
                           ("",) if family == socket.AF_INET else CARRIED)
            if family == socket.AF_INET:
                texts.append(f"priority {REST + STOPPED - 1} from {all_} {ASKED} table 254")
        for text in texts:
            setting.add_routing_rule(NM.IPRoutingRule.from_string(
                text, NM.IPRoutingRuleAsStringFlags.AF_INET if family == socket.AF_INET
                else NM.IPRoutingRuleAsStringFlags.AF_INET6, None))
    choice = connection.get_setting_by_name("user")
    if not choice and not tailscale:
        choice = NM.SettingUser.new()
        connection.add_setting(choice)
    if choice:
        choice.set_data(CHOICE, None if tailscale else "outside")
