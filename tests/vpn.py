#!/usr/bin/python3 -I
# SPDX-License-Identifier: GPL-3.0-or-later
"""Tests qml/Mgem/Vpn/vpn.py with the real NetworkManager, WireGuard and OpenVPN, by "dev network":
    vpn.py routes    what goes through a VPN and beside it, with Tailscale's packets inside and outside
    vpn.py tight     what the network that the computer is on gets to see, and a server that is gone
    vpn.py files     what is made of files from outside, what is kept, and who can see it
    vpn.py login     passwords for OpenVPN
    vpn.py make      VPNs that are made of what is typed
    vpn.py windows   two windows at once, one that is closed too soon, and files that are left
All of it is in one container without a network, with the mgem-change that is in dist/helpers. A namespace, "net", is the
internet and has the servers. Tailscale is stood in for by its rules, a device and packets with its mark. What the
packets arrive by is counted in "net"."""
import glob
import json
import os
import re
import select
import subprocess
import sys
import time

if subprocess.run(["bash", os.path.join(os.path.dirname(os.path.abspath(__file__)), "container.sh")]).returncode:
    sys.exit(2)
if os.getuid() != 0:
    sys.exit("This changes the network. It is for the container, by dev network.")

LAB, HOME = "/tmp/lab", "/home/dev"
HELPER = "/mgem/qml/Mgem/Vpn/vpn.py"
MARK = str(0x80000)
failed = False


def sh(text, check=True, **more):
    done = subprocess.run(["bash", "-c", text], capture_output=True, text=True, **more)
    if check and done.returncode:
        sys.exit(f"{text}\n{done.stdout}{done.stderr}")
    return done.stdout.strip()


def net(text, **more):
    return sh(f"nsenter --net=/run/netns/net bash -c '{text}'", **more)


def check(what, found, expected):
    global failed
    if found == expected:
        print("PASS", what)
    else:
        failed = True
        print(f"FAIL {what}: {found!r}, not {expected!r}")


def person(command):
    """The start of a command that is run as the person at the computer, with a login."""
    return ["systemd-run", "--quiet", "--pipe", "--wait", "-p", "User=dev", "-p", "PAMName=made-up-login", *command]


def world():
    """Lays out the network, once."""
    sh("install -m 0711 /mgem/dist/helpers/mgem-change /usr/libexec/")
    sh(f"""set -e; umask 077; mkdir -p {LAB}; cd {LAB}
for one in server client; do wg genkey > $one.wg; wg pubkey < $one.wg > $one.wgpub; done; wg genpsk > shared
ip netns add net; ip link add eth0 type veth peer name wire netns net""")
    net(f"""set -e; ip link set lo up; ip link set wire up
ip addr add 192.168.50.1/24 dev wire; ip addr add 192.168.60.1/24 dev wire; ip addr add 192.168.50.9/24 dev wire
ip -6 addr add fd50::1/64 dev wire nodad
ip link add inet type dummy; ip link set inet up; ip addr add 203.0.113.10/32 dev inet; ip addr add 198.51.100.7/32 dev inet
ip -6 addr add 2001:db8:1::10/128 dev inet nodad; ip -6 addr add 2001:db8:2::7/128 dev inet nodad
sysctl -qw net.ipv4.ip_forward=1 net.ipv6.conf.all.forwarding=1
ip link add wgs type wireguard
wg set wgs listen-port 51820 private-key {LAB}/server.wg peer $(cat {LAB}/client.wgpub) preshared-key {LAB}/shared allowed-ips 10.9.0.2/32,fd09::2/128
ip addr add 10.9.0.1/24 dev wgs; ip -6 addr add fd09::1/64 dev wgs nodad; ip link set wgs up""")
    rules = "".join(f"""meta nfproto ip{v} ip{'6' if v == 'v6' else ''} daddr {to} iifname {sign} "wire" counter name {way}{v}
""" for v, to in (("v4", "198.51.100.7"), ("v6", "2001:db8:2::7")) for sign, way in (("", "out"), ("!=", "in")))
    rules += """udp dport 53 iifname "wire" counter name outdns\nudp dport 53 iifname != "wire" counter name indns\n"""
    with open(f"{LAB}/seen", "w") as file:
        file.write("table inet seen { counter outv4 {}\ncounter inv4 {}\ncounter outv6 {}\ncounter inv6 {}\n"
                   "counter outdns {}\ncounter indns {}\n"
                   "chain i { type filter hook prerouting priority -300;\n" + rules + "}\n}\n")
    net(f"nft -f {LAB}/seen")
    sh("""set -e
nmcli con add type ethernet ifname eth0 con-name lan ip4 192.168.50.2/24 gw4 192.168.50.1 ipv4.dns 192.168.50.1 ip6 fd50::2/64 gw6 fd50::1
nmcli con add type ethernet ifname eth0 con-name other autoconnect no ip4 192.168.60.2/24 gw4 192.168.60.1
nmcli con up lan
ip link add tailscale0 type dummy; ip link set tailscale0 up; ip addr add 100.100.1.1/32 dev tailscale0
ip route add 100.64.0.0/10 dev tailscale0 table 52; ip -6 route add fd7a:115c:a1e0::/48 dev tailscale0 table 52
for f in -4 -6; do
 ip $f rule add pref 5210 fwmark 0x80000/0xff0000 table main; ip $f rule add pref 5230 fwmark 0x80000/0xff0000 table default
 ip $f rule add pref 5250 fwmark 0x80000/0xff0000 type unreachable; ip $f rule add pref 5270 table 52
done
printf '#!/bin/sh\\n' > /usr/local/bin/tailscale; chmod 755 /usr/local/bin/tailscale""")
    # A person at the computer may do this; the login that is made up here has no seat.
    with open("/etc/polkit-1/rules.d/10-test.rules", "w") as file:
        file.write("polkit.addRule(function(a, s) { if (/NetworkManager.(settings.modify.own|network-control)$/"
                   ".test(a.id)) return 'yes'; });\n")
    sh("systemctl restart polkit")
    certificates()


def certificates():
    sh(f"""set -e; cd {LAB}
openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes -keyout ca.key -out ca.crt -subj /CN=made-up -days 30
for n in server client; do
 openssl req -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes -keyout $n.key -out $n.csr -subj /CN=$n
 printf 'extendedKeyUsage=%sAuth\\nkeyUsage=digitalSignature\\n' $n > ext
 openssl x509 -req -in $n.csr -CA ca.crt -CAkey ca.key -CAcreateserial -out $n.crt -days 30 -extfile ext
done
openssl ec -in client.key -aes256 -passout pass:keypass -out locked.key; openvpn --genkey tls-crypt tc.key
printf '#!/bin/bash\\n{{ read -r u; read -r p; }} < "$1"\\n[ "$u" = ann ] && [ "$p" = "open sesame" ]\\n' > check
chmod 755 {LAB} check""")


def server(port, push, *more):
    """Starts an OpenVPN server that gives IPv4 alone, both with "6" in "push", or IPv6 alone with "only 6"."""
    gives = ["--server-ipv6", f"fd{port - 1100}::/64"] if "6" in push else []
    gives += ["--server", f"10.20.{port - 1190}.0", "255.255.255.0"] if "only" not in push else []
    log = open(f"{LAB}/log-{port}", "w")
    return subprocess.Popen(
        ["nsenter", "--net=/run/netns/net", "openvpn", "--port", str(port), "--proto", "udp6", "--multihome", "--dev",
         f"tun{port}", "--dev-type", "tun", *gives, "--topology", "subnet",
         "--ca", "ca.crt", "--cert", "server.crt", "--key", "server.key", "--dh", "none", "--tls-crypt", "tc.key",
         "--duplicate-cn", *more], cwd=LAB, stdout=log, stderr=log)


def read(name):
    with open(f"{LAB}/{name}") as file:
        return file.read().strip()


def wireguard(allowed="0.0.0.0/0, ::/0", address="10.9.0.2/24, fd09::2/64", endpoint="203.0.113.10:51820", more=""):
    return f"""[Interface]
PrivateKey = {read('client.wg')}
Address = {address}
DNS = 10.9.0.1
{more}
[Peer]
PublicKey = {read('server.wgpub')}
PresharedKey = {read('shared')}
Endpoint = {endpoint}
AllowedIPs = {allowed}
"""


def openvpn(port, more="", parts=("ca:ca.crt", "cert:client.crt", "key:client.key", "tls-crypt:tc.key")):
    inside = "".join(f"<{name}>\n{read(file)}\n</{name}>\n" for name, file in (one.split(":") for one in parts))
    return f"client\ndev tun\nproto udp\nremote 203.0.113.10 {port}\nremote-cert-tls server\n{more}\n{inside}"


def given(name, text, folder="given"):
    """Puts a file where the person has it, and returns its path."""
    path = f"{HOME}/{folder}/{name}"
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "wb") as file:
        file.write(text if isinstance(text, bytes) else text.encode())
    sh(f"chown -R dev: {HOME}/given")
    return path


class Helper:
    """The script, as the person runs it."""

    def __init__(self, home=HOME):
        self.process = subprocess.Popen(person(["/usr/bin/env", f"HOME={home}", "/usr/bin/python3", "-I", HELPER]),
                                        stdin=subprocess.PIPE, stdout=subprocess.PIPE)
        self.rest = b""
        self.number, self.state, self.said, self.asked, self.failures = 0, None, [], None, []
        self.until(lambda: self.state)

    def hear(self, patience=25):
        """Returns the next thing that it says, or None when it says nothing for so long."""
        end = time.monotonic() + patience
        while b"\n" not in self.rest:
            if not select.select([self.process.stdout], [], [], max(0, end - time.monotonic()))[0]:
                return None
            data = os.read(self.process.stdout.fileno(), 65536)
            if not data:
                sys.exit("The helper has ended")
            self.rest += data
        line, self.rest = self.rest.split(b"\n", 1)
        self.said.append(line.decode())
        told = json.loads(line)
        self.state = told.get("state", self.state)
        self.asked = told.get("asked", self.asked)
        self.failures += [told["failed"]] if "failed" in told else []
        return told

    def until(self, true, patience=25):
        """Listens until something is so."""
        end = time.monotonic() + patience
        while not true():
            if not self.hear(max(0, end - time.monotonic())):
                return False
        return True

    def ask(self, do, **more):
        self.number += 1
        self.process.stdin.write((json.dumps({"id": self.number, "do": do, **more}) + "\n").encode())
        self.process.stdin.flush()
        while told := self.hear():
            if told.get("id") == self.number:
                del told["id"]
                return told
        sys.exit(f"{do} is not answered")

    def vpn(self, uuid):
        return next((one for one in self.state["vpns"] if one["uuid"] == uuid), None)

    def add(self, name, text, folder="given"):
        looked = self.ask("look", path=given(name, text, folder))
        if "problem" in looked:
            sys.exit(f"{name}: {looked}")
        uuid = self.ask("add", name=looked["name"])["uuid"]
        self.until(lambda: self.vpn(uuid))
        return uuid

    def up(self, uuid):
        self.ask("connect", uuid=uuid)
        done = self.until(lambda: self.vpn(uuid)["state"] == "up" or self.failures)
        time.sleep(1)
        return done and not self.failures

    def down(self, uuid):
        self.ask("disconnect", uuid=uuid)
        self.until(lambda: self.vpn(uuid)["state"] == "down")
        time.sleep(0.5)

    def end(self):
        self.process.stdin.close()
        return self.process.wait(10)


def counted():
    """Returns what was seen on the internet since the last time, by the names of the counters."""
    told = json.loads(net("nft -j reset counters"))["nftables"]
    return {one["counter"]["name"] for one in told if one.get("counter", {}).get("packets")}


def names():
    """Asks for a name as programs do, and returns whom that was asked of, "in" or "out" of a VPN."""
    sh("resolvectl flush-caches")
    counted()
    sh(f"timeout 4 resolvectl query --legend=no made-up-{time.monotonic_ns()}.example.org", check=False)
    return "+".join(sorted(name[:-3] for name in counted() if name.endswith("dns")))


def ways():
    """Sends packets as others do and as Tailscale does, and returns the way each took, "in" or "out" of a VPN, or
    "none", for: others by IPv4, Tailscale by IPv4, others by IPv6, Tailscale by IPv6."""
    def count():
        return [name[:-2] for name in counted() if name.endswith(("v4", "v6"))]
    count()
    found = []
    for to in ("198.51.100.7", "2001:db8:2::7"):
        for mark in ([], ["-m", MARK]):
            answered = subprocess.run(["ping", "-c1", "-W2", *mark, to], capture_output=True).returncode == 0
            way = "+".join(count()) or "none"
            found.append(way if answered or way == "none" else way + " without an answer")
    return " ".join(found)


def laid():
    """Returns all rules and routes."""
    return set(sh("ip rule; ip -6 rule | sed 's/^/6 /'; ip route show table all; ip -6 route show table all").split("\n"))


def leads(to, mark="0"):
    """Returns the device by which packets go to an address."""
    return re.search(r" dev (\S+)", sh(f"ip route get {to} mark {mark}"))[1]


OUT = "out out out out"


def routes():
    servers = [server(1194, "6", "--push", "redirect-gateway def1 ipv6"),
               server(1195, "4", "--push", "redirect-gateway def1"),
               server(1196, "6", "--push", "route 10.88.0.0 255.255.0.0")]
    helper = Helper()
    # Until the addresses for IPv6 are tried and taken.
    time.sleep(3)
    before = laid()
    check("without a VPN all goes outside", ways(), OUT)
    kinds = {"WireGuard": helper.add("Office WG.conf", wireguard()),
             "OpenVPN": helper.add("Office.ovpn", openvpn(1194)),
             "WireGuard over IPv6": helper.add("six.conf", wireguard(endpoint="[2001:db8:1::10]:51820")),
             "WireGuard in halves": helper.add("half.conf", wireguard("0.0.0.0/1, 128.0.0.0/1, ::/1, 8000::/1"))}
    for name, uuid in kinds.items():
        check(f"{name} is not up by itself", helper.vpn(uuid)["state"], "down")
        check(f"{name} comes up", helper.up(uuid), True)
        if name == "WireGuard":
            helper.until(lambda: len(helper.vpn(uuid)["addresses"]) == 2, 5)
            check("the addresses that it gives are told", sorted(helper.vpn(uuid)["addresses"]),
                  ["10.9.0.2", "fd09::2"])
        check(f"{name}: Tailscale goes inside", ways(), "in in in in")
        check(f"{name}: what is on the LAN stays there, for Tailscale too",
              (leads("192.168.50.9"), leads("192.168.50.9", MARK)),
              ("eth0", "eth0"))
        check(f"{name}: Tailscale's own network is reached by it", leads("100.101.2.3"), "tailscale0")
        if name.startswith("WireGuard"):
            helper.until(lambda: not helper.vpn(uuid)["silent"], 5)
            check(f"{name}: the server has answered", helper.vpn(uuid)["silent"], False)
        helper.down(uuid)
        for _ in range(10):
            if laid() == before:
                break
            time.sleep(0.5)
        check(f"{name}: all is as before when it is down", laid() ^ before, set())
        if name == "WireGuard":
            check("and none when it is down", helper.vpn(uuid)["addresses"], [])
        if name in ("WireGuard", "OpenVPN"):
            helper.ask("change", uuid=uuid, tailscale=False)
            helper.until(lambda: not helper.vpn(uuid)["inside"])
            helper.up(uuid)
            check(f"{name}: Tailscale can be outside", ways(), "in out in out")
            sh("nmcli con up other")
            time.sleep(1)
            if helper.vpn(uuid)["state"] != "up" or name == "OpenVPN":
                helper.until(lambda: helper.vpn(uuid)["state"] == "down", 3)
                helper.failures.clear()
                helper.up(uuid)
            time.sleep(5)
            check(f"{name}: also on another network", ways().split()[:2], ["in", "out"])
            sh("nmcli con up lan")
            time.sleep(1)
            helper.until(lambda: False, 2)
            helper.failures.clear()
            if helper.vpn(uuid)["state"] != "down":
                helper.down(uuid)
            check(f"{name}: and nothing is left of it", ways(), OUT)
    for name, uuid in (("WireGuard", helper.add("four.conf", wireguard("0.0.0.0/0", "10.9.0.2/24"))),
                       ("OpenVPN", helper.add("four.ovpn", openvpn(1195)))):
        helper.up(uuid)
        check(f"{name} with IPv4 alone: no IPv6 goes outside", ways(), "in in none none")
        helper.down(uuid)
    some = helper.add("some.conf", wireguard("10.9.0.0/24"))
    helper.up(some)
    check("WireGuard for a network of its own leaves all else", (ways(), leads("10.9.0.1")), (OUT, "some"))
    helper.down(some)
    ovpn = helper.add("some.ovpn", openvpn(1196))
    helper.ask("change", uuid=ovpn, everything=False, tailscale=True)
    helper.until(lambda: not helper.vpn(ovpn)["everything"])
    helper.up(ovpn)
    check("so does OpenVPN", (ways(), leads("10.88.0.1")), (OUT, "tun0"))
    helper.down(ovpn)
    for uuid in (*kinds.values(), some, ovpn):
        helper.ask("remove", uuid=uuid)
    helper.until(lambda: len(helper.state["vpns"]) == 2, 3)
    check("removed ones are gone, with their keys", (len(helper.state["vpns"]), len(glob.glob(PEMS))), (2, 4))
    check("nothing is told but beside", helper.state["tailscale"], "beside")
    sh("ip route add default dev tailscale0 table 52")
    helper.ask("exit")
    helper.until(lambda: helper.state["tailscale"] == "exit", 3)
    check("an exit node is seen", helper.state["tailscale"], "exit")
    helper.end()
    for one in servers:
        one.terminate()


def tight():
    servers = {port: server(port, push, *more) for port, push, *more in (
        (1194, "6", "--push", "redirect-gateway def1 ipv6", "--push", "dhcp-option DNS 10.20.4.1", "--keepalive", "2",
         "6"), (1195, "4", "--push", "redirect-gateway def1"),
        (1197, "only 6", "--push", "redirect-gateway ipv6 !ipv4"))}
    helper = Helper()
    time.sleep(3)
    check("without a VPN names are asked of the LAN", names(), "out")
    # As a network can send by DHCP.
    lured = ("198.51.100.0/24 via 192.168.50.1", "198.51.100.7/32 via 192.168.50.1", "128.0.0.0/1 via 192.168.50.1",
             "2001:db8:2::7/128 via fd50::1", "2000::/3 via fd50::1")
    four = {"WireGuard with IPv4 alone": helper.add("four.conf", wireguard("0.0.0.0/0", "10.9.0.2/24")),
            "OpenVPN with IPv4 alone": helper.add("four.ovpn", openvpn(1195)),
            "the same by way of IPv6": helper.add("by six.ovpn", openvpn(1195).replace("203.0.113.10", "2001:db8:1::10")
                                                  .replace("proto udp", "proto udp6"))}
    both = {"WireGuard": helper.add("both.conf", wireguard()), "OpenVPN": helper.add("both.ovpn", openvpn(1194)),
            "WireGuard with halves on two lines": helper.add("lines.conf", wireguard(
                "0.0.0.0/1\nAllowedIPs = 128.0.0.0/1\nAllowedIPs = ::/1, 8000::/1"))}
    check("before the server has said it, it is not known what OpenVPN carries",
          (helper.vpn(both["OpenVPN"])["carries"], helper.vpn(both["OpenVPN"])["dns"]), ([None, None], None))
    for name, uuid in (four | both).items():
        carries = [True, name in both]
        check(f"{name} comes up", helper.up(uuid), True)
        helper.until(lambda: helper.vpn(uuid)["carries"] == carries, 3)
        check(f"{name}: it is told what goes through it", (helper.vpn(uuid)["carries"], helper.vpn(uuid)["stops"]),
              (carries, [True, True]))
        check(f"{name}: and that is so", ways(), "in in in in" if name in both else "in in none none")
        for way in lured:
            sh(f"ip {'-6' if ':' in way else ''} route add {way} dev eth0")
        found = ways()
        check(f"{name}: also when the network says other ways", found, "in in in in" if name in both else "in in none none")
        for way in lured:
            sh(f"ip {'-6' if ':' in way else ''} route del {way} dev eth0")
        check(f"{name}: the LAN is reached", (leads("192.168.50.9"), leads("fd50::1"), leads("192.168.50.9", MARK)),
              ("eth0", "eth0", "eth0"))
        own = "WireGuard" in name or name == "OpenVPN"
        check(f"{name}: names are asked where it is told", (names(), helper.vpn(uuid)["dns"]),
              ("in", True) if own else ("out", False))
        if own:
            claimed = "10.9.0.1" if "WireGuard" in name else "10.20.4.1"
            sh(f"ip route add {claimed}/32 via 192.168.50.1 dev eth0")
            check(f"{name}: the network cannot claim the address of its server for names",
                  (names(), "eth0" in (leads(claimed), leads(claimed, MARK))), ("in", False))
            sh(f"ip route del {claimed}/32 via 192.168.50.1 dev eth0")
        helper.down(uuid)
    check("then names are asked of the LAN again", names(), "out")
    nameless = helper.ask("look", path=given("quiet.conf", wireguard().replace("DNS = 10.9.0.1", "")))
    check("a file without a server for names is told of", nameless.get("dns"), False)
    # The question is bound to the card. The router must not answer there for an address of the internet.
    net("sysctl -qw net.ipv4.conf.wire.arp_ignore=1")
    sh("nmcli con mod lan ipv4.dns 198.51.100.7; nmcli con up lan")
    time.sleep(3)
    check("a public server for names is reached without a VPN", names(), "out")
    check("a VPN without one comes up", helper.up(four["OpenVPN with IPv4 alone"]), True)
    check("then the public one of the LAN is not reached", names(), "")
    helper.down(four["OpenVPN with IPv4 alone"])
    sh("nmcli con mod lan ipv4.dns 192.168.50.1; nmcli con up lan")
    time.sleep(3)
    strict(helper)
    six_alone(helper)
    six = helper.add("six.conf", wireguard("::/0", "fd09::2/64"))
    check("one for IPv6 alone is for everything there", [helper.vpn(six)[one] for one in ("everything", "carries", "stops")],
          [True, [False, True], [False, True]])
    helper.up(six)
    check("it leaves IPv4 alone, but has all of Tailscale", ways(), "out none in in")
    helper.down(six)
    helper.ask("change", uuid=six, tailscale=False)
    helper.up(six)
    check("or none of it", ways(), "out out in out")
    helper.down(six)
    ovpn = both["OpenVPN"]
    for change in ({"tailscale": False}, {"everything": False}, {"everything": True}):
        helper.ask("change", uuid=ovpn, **change)
        helper.until(lambda: helper.vpn(ovpn)["everything"] == change.get("everything", True)
                     and not helper.vpn(ovpn)["inside"], 3)
    check("Tailscale stays outside after certain networks and back", helper.vpn(ovpn)["inside"], False)
    helper.up(ovpn)
    servers[1194].kill()
    servers[1194].wait()
    begun = time.monotonic()
    while time.monotonic() - begun < 40 and not (helper.vpn(ovpn)["silent"] or helper.vpn(ovpn)["state"] != "up"):
        subprocess.run(["ping", "-c1", "-W1", "198.51.100.7"], capture_output=True)
        helper.until(lambda: helper.vpn(ovpn)["silent"], 1)
    check("a server that is gone is told of", helper.vpn(ovpn)["silent"] or helper.vpn(ovpn)["state"] != "up", True)
    if helper.vpn(ovpn)["state"] == "up":
        check("until the VPN ends nothing goes past it", ways().split()[0], "none")
    helper.end()
    for one in servers.values():
        one.terminate()


def strict(helper):
    """A firewall that lets in only what comes by the way that leads to its sender, as firewalld writes it."""
    literal = helper.add("strict.conf", wireguard(endpoint="[2001:db8:1::10]:51820"))
    named = helper.ask("look", path=given("named.conf", wireguard(endpoint="vpn.example.org:51820")))
    check("a server that is found by name can be looked at", named.get("kind"), "wireguard")
    named = helper.ask("add", name="named")["uuid"]
    helper.until(lambda: helper.vpn(named))
    check("which servers have a name is told",
          (helper.vpn(literal)["named"], helper.vpn(named)["named"]), (False, True))
    with open(f"{LAB}/strict", "w") as file:
        file.write("table inet strict {\nchain p {\ntype filter hook prerouting priority -290;\n"
                   "meta nfproto ipv6 fib saddr . mark . iif oif missing drop\n}\n}\n")
    sh(f"nft -f {LAB}/strict")
    helper.up(literal)
    check("a server reached by IPv6 answers through a strict firewall", ways(), "in in in in")
    check("other people's packets to it go inside", "eth0" in sh(
        "runuser -u dev -- ip -6 route get 2001:db8:1::10 uid 1000"), False)
    helper.down(literal)
    sh("nft delete table inet strict")


def six_alone(helper):
    """An OpenVPN server without IPv4."""
    def sent(before):
        counted()
        sh(before + """python3 -c 'import socket
socket.socket(2, 2).sendto(b"x", ("198.51.100.7", 9))'""", check=False)
        time.sleep(0.5)
        return "+".join(sorted(counted())) or "none"

    uuid = helper.add("only six.ovpn", openvpn(1197))
    check("OpenVPN with IPv6 alone comes up", helper.up(uuid), True)
    helper.until(lambda: helper.vpn(uuid)["carries"] == [False, True], 3)
    check("it is told that it has IPv6, which came in pieces", (helper.vpn(uuid)["carries"], helper.vpn(uuid)["stops"]),
          ([False, True], [True, True]))
    check("and IPv4 is stopped", ways(), "none none in in")
    sh("""set -e; ip netns add box; ip link add vbox type veth peer name eth0 netns box
ip addr add 172.30.0.1/24 dev vbox; ip link set vbox up; sysctl -qw net.ipv4.ip_forward=1
into="nsenter --net=/run/netns/box ip"; $into addr add 172.30.0.2/24 dev eth0; $into link set eth0 up
$into route add default via 172.30.0.1""")
    check("so is UDP, from a container too, but not root's",
          (sent("runuser -u dev -- "), sent("nsenter --net=/run/netns/box "), sent("")), ("none", "none", "outv4"))
    helper.down(uuid)
    check("and they are back when that is down",
          (sent("runuser -u dev -- "), sent("nsenter --net=/run/netns/box ")), ("outv4", "outv4"))
    sh("ip netns del box")


PEMS = f"{HOME}/.local/share/networkmanagement/certificates/nm-openvpn/*"


def files():
    helper = Helper()
    secrets = [read("client.wg"), read("shared"), read("client.key").split("\n")[1]]
    looked = lambda name, text, folder="given": helper.ask("look", path=given(name, text, folder))
    hooks = "PostUp = touch /tmp/owned\npredown=x\nTable = 777\nFwMark = 0x80000\nSaveConfig = true\nJc = 3"
    found = looked("hooks.conf", wireguard(more=hooks))
    check("what WireGuard's file has beside", found, {"kind": "wireguard", "name": "hooks", "everything": True,
                                                      "login": False, "carries": [True, True], "stops": [True, True],
                                                      "dns": True,
                                                      "left": {"commands": ["PostUp", "predown"],
                                                               "others": ["Table", "FwMark", "Jc"]}})
    helper.ask("add", name="a name that is far too long for an interface \u202e evil")
    helper.until(lambda: helper.state["vpns"])
    check("a long name is kept, without what cannot be seen", helper.state["vpns"][0]["name"],
          "a name that is far too long for an interface evil")
    stored = sh("cat /etc/NetworkManager/system-connections/a*")
    check("nothing of the commands is kept", [one for one in ("owned", "777", "PostUp") if one in stored], [])
    check("it is for the person alone and does not connect by itself",
          ("permissions=user:dev:;" in stored, "autoconnect=false" in stored), (True, True))
    check("another account does not see it", sh("runuser -u nobody -- nmcli -g NAME con show | grep -c interface",
                                                check=False), "0")
    public = helper.ask("public", uuid=helper.state["vpns"][0]["uuid"])
    check("its public key can be had", public, {"text": read("client.wgpub")})
    bad = """script-security 2
up "/tmp/evil.sh x"
plugin /tmp/evil.so
--down /tmp/evil
management 127.0.0.1 7505
dhcp-option DNS 9.9.9.9
http-proxy 192.0.2.1 80 /etc/passwd
auth-user-pass /etc/passwd
verb 3 # a word"""
    found = looked("bad.ovpn", openvpn(1194, bad))
    check("what OpenVPN's file has beside", found, {"kind": "openvpn", "name": "bad", "everything": True,
                                                    "login": True, "carries": [None, None], "stops": [True, True],
                                                    "dns": None, "left": {
        "commands": ["up", "plugin", "down"], "others": ["management", "dhcp-option"]}})
    first = helper.ask("add", name="same")["uuid"]
    stored = sh("cat /etc/NetworkManager/system-connections/same*")
    check("nothing of that is kept either", [one for one in ("evil", "passwd", "7505") if one in stored], [])
    keys = {path: open(path).read() for path in glob.glob(PEMS)}
    check("its key is in a file for the person alone", {oct(os.stat(path).st_mode & 0o777) for path in keys}, {"0o600"})
    looked("bad.ovpn", openvpn(1194, parts=("ca:ca.crt", "cert:server.crt", "key:server.key")))
    helper.ask("add", name="same")
    check("a second one with the same name leaves the key of the first", {path: open(path).read() for path in keys},
          keys)
    helper.ask("remove", uuid=first)
    check("removing it takes its files alone", (len(glob.glob(PEMS)), [path for path in keys if os.path.exists(path)]),
          (3, []))
    beside = "client\ndev tun\nremote 203.0.113.10 1194\nca ca.crt\ncert sub/c.crt\nkey \"sub/the key\"\ntls-auth ta.key 1\n"
    for name, file in (("ca.crt", "ca.crt"), ("sub/c.crt", "client.crt"), ("sub/the key", "client.key"),
                       ("ta.key", "tc.key")):
        given(name, read(file))
    check("files beside it are taken in", looked("beside.ovpn", beside).get("kind"), "openvpn")
    for what, text, problem in (
            ("a path", beside.replace("sub/c.crt", "/etc/passwd"), "elsewhere"),
            ("a way out of the folder", beside.replace("sub/c.crt", "../../../../etc/passwd"), "elsewhere"),
            ("a file that is not there", beside.replace("sub/c.crt", "none"), "missing"),
            ("a file that is no certificate", beside.replace("sub/c.crt", "beside.ovpn"), "part")):
        check(f"{what} is refused", looked("beside.ovpn", text).get("problem"), problem)
    os.symlink("/etc/passwd", f"{HOME}/given/link")
    check("so is a link that leads out", looked("beside.ovpn", beside.replace("sub/c.crt", "link")).get("problem"),
          "elsewhere")
    given(".hidden/c.crt", read("client.crt"))
    check("and one in a hidden folder", looked("beside.ovpn",
                                               beside.replace("sub/c.crt", ".hidden/c.crt")).get("problem"),
          "elsewhere")
    sh(f"cd {LAB}; openssl pkcs12 -export -in client.crt -inkey client.key -certfile ca.crt -passout pass:x -out all.p12")
    given("all.p12", open(f"{LAB}/all.p12", "rb").read())
    check("a PKCS#12 file does for the three", looked("p12.ovpn", "client\nremote a 1\npkcs12 all.p12\n").get("kind"),
          "openvpn")
    blocks = "client\n<connection>\nremote a 1194\nproto tcp\n</connection>\n<ca>\n" + read("ca.crt") + "\n</ca>\n" \
        "<auth-user-pass>\nann\nsecret\n</auth-user-pass>\n"
    found = looked("blocks.ovpn", blocks)
    check("a password in the file is not taken in", (found.get("login"), found.get("left", {}).get("others")),
          (True, ["auth-user-pass"]))
    uuid = helper.ask("add", name="blocks")["uuid"]
    check("a server in a block is", "remote=a:1194:tcp" in sh("cat /etc/NetworkManager/system-connections/blocks*"),
          True)
    helper.ask("remove", uuid=uuid)
    for name, text, problem in (
            ("large.conf", wireguard(more="# " + "x" * 1_100_000), "large"),
            ("nul.conf", wireguard(more="A\0B = 1"), "garbled"),
            ("escape.conf", wireguard(more="# \x1b[2J"), "garbled"), ("binary.ovpn", bytes(range(256)), "garbled"),
            ("text.conf", "hello = world", "unknown"), ("line.conf", wireguard(more="nonsense"), "line"),
            ("open.ovpn", "client\nremote a 1\n<ca>\nabc", "line"),
            ("key.conf", wireguard().replace("PrivateKey = ", "PrivateKey = x"),
                                                                    "meaning")):
        check(f"{name} is refused", looked(name, text).get("problem"), problem)
    key = read("client.wg")
    for what, text in (("without a sign", wireguard().replace("PrivateKey = ", "PrivateKey ")),
                       ("on a line of its own", wireguard().replace("PrivateKey = ", "PrivateKey =\n"))):
        found = looked("key.conf", text)
        check(f"a key {what} is told of by its line alone", found, {"problem": "line", "line": found.get("line")})
        check("and that is a number", type(found.get("line")), int)
    inside = "".join(read("client.key").split("\n")[1:-1])
    found = looked("capitals.ovpn", openvpn(1194).replace("<key>", "<KEY>").replace("</key>", "</KEY>"))
    check("a block in capitals is no lines", found.get("left"), {"commands": [], "others": []})
    loose = "".join(f"\n{inside[start:start + 20]}" for start in range(0, len(inside), 20))
    check("nor is any of a key shown that stands loose", looked("loose.ovpn", openvpn(1194, loose))["left"]["others"],
          ["?"])
    for name in ("default", "all"):
        check(f"a file can be called {name}.conf", looked(f"{name}.conf", wireguard()).get("name"), name)
        helper.ask("remove", uuid=helper.ask("add", name=name)["uuid"])
    many = "".join(f"x{number}\n" for number in range(120_000))
    for name, text in (("empty lines", "\n" * 999_000), ("blanks", (" " * 1999 + "\n") * 499),
                       ("signs", "client\nremote a 1\n" + ("\"\\" * 990 + "\n") * 499),
                       ("names", "client\nremote a 1\n" + many),
                       ("servers", "client\n" + "remote a.example.org 1194\n" * 38_000),
                       ("networks", wireguard("10.0.0.1/32") + "AllowedIPs = 10.0.0.2/32, 10.1.0.0/16\n" * 25_000),
                       ("wide networks", wireguard(", ".join(["10.0.0.1/32"] * 140)) + f"AllowedIPs = {', '.join(['10.0.0.1'] * 140)}\n" * 12)):
        path, begun = given("worst.conf", text), time.monotonic()
        helper.ask("look", path=path)
        check(f"a file of {name} does not hold up the rest", time.monotonic() - begun < 3, True)
    looked("long.ovpn", openvpn(1194, "auth-user-pass"))
    uuid = helper.ask("add", name="long")["uuid"]
    helper.until(lambda: helper.vpn(uuid))
    helper.ask("change", uuid=uuid, username="ann  " + "x" * 100)
    helper.until(lambda: helper.vpn(uuid)["username"], 3)
    check("a long name at the server is kept whole", helper.vpn(uuid)["username"], "ann  " + "x" * 100)
    for wrong in ("a\nb", "x" * 300, " "):
        check(f"{wrong[:5]!r} is refused as one", helper.ask("change", uuid=uuid, username=wrong).get("problem"), "field")
    check("its files go with it", helper.vpn(uuid).get("apart"), False)
    own = given("own.key", read("client.key"))
    sh(f"nmcli con add type vpn vpn-type openvpn con-name theirs connection.permissions user:dev "
       f"vpn.data 'connection-type=tls,remote=a,key={own}'")
    theirs = lambda: next((one for one in helper.state["vpns"] if one["name"] == "theirs"), None)
    helper.until(theirs, 5)
    check("those of another program's do not, and it stops nothing", (theirs().get("apart"), theirs().get("stops")),
          (True, [False, False]))
    check("so is a folder", helper.ask("look", path=f"{HOME}/given").get("problem"), "unread")
    os.mkfifo(f"{HOME}/given/pipe.conf")
    check("and a pipe", helper.ask("look", path=f"{HOME}/given/pipe.conf").get("problem"), "unread")
    check("nothing is added that was not looked at", helper.ask("add", name="x").get("problem"), "gone")
    check("no answer has a secret in it", [one for one in secrets if one in "".join(helper.said)], [])
    helper.end()
    check("nothing is left in memory", glob.glob("/run/user/1000/mgem-keys-*"), [])


def windows():
    running = server(1194, "6", "--auth-user-pass-verify", f"{LAB}/check", "via-file", "--script-security", "2",
                     "--verify-client-cert", "none")
    first, second = Helper(), Helper()
    uuid = second.add("pass.ovpn", openvpn(1194, "auth-user-pass", ("ca:ca.crt", "tls-crypt:tc.key")))
    second.ask("change", uuid=uuid, username="ann")
    for name, helper in (("second", second), ("first", first)):
        helper.until(lambda: helper.vpn(uuid), 5)
        helper.ask("connect", uuid=uuid)
        helper.until(lambda: helper.asked or helper.failures)
        check(f"the {name} window gets the question", helper.asked and helper.asked["uuid"], uuid)
        helper.ask("answer", text="open sesame")
        helper.until(lambda: helper.vpn(uuid)["state"] == "up")
        check(f"and connects", helper.vpn(uuid)["state"], "up")
        helper.down(uuid)
    other = first.add("office.conf", wireguard("10.9.0.0/24"))
    first.up(other)
    second.asked = None
    second.ask("connect", uuid=uuid)
    second.until(lambda: second.asked)
    second.ask("answer", text="open sesame")
    second.until(lambda: second.vpn(uuid)["state"] == "up")
    check("two VPNs can be up at once", (second.vpn(uuid)["state"], second.vpn(other)["state"], leads("10.9.0.1")),
          ("up", "up", "office"))
    first.down(other)
    second.down(uuid)
    second.ask("remove", uuid=uuid)
    first.end()
    # A window that is closed, or ended, while something is added.
    for name in "abcdefgh":
        second.ask("look", path=given(f"{name}.ovpn", openvpn(1194)))
        second.process.stdin.write((json.dumps({"id": 99, "do": "add", "name": name}) + "\n").encode())
        second.process.stdin.flush()
        time.sleep(0.01 * (ord(name) - 97))
        sh("kill $(pgrep -u dev -f '^/usr/bin/python3 -I .*/vpn[.]py')")
        second.process.wait(10)
        second = Helper()
    kept = {one["uuid"] for one in second.state["vpns"]}
    copy = second.add("copied.ovpn", openvpn(1194))
    sh(f"nmcli con clone {copy} again; nmcli con delete {copy}")
    gone = second.add("gone.ovpn", openvpn(1194))
    sh(f"nmcli con delete {gone}")
    own = PEMS.replace("*", "office-key.pem")
    second.end()
    # Adds that did not end: one that was killed, one just now, one on another computer with this home, and one that
    # NetworkManager had already.
    dead, now, afar = (f"0000000{number}-0000-4000-8000-000000000000" for number in range(3))
    path = lambda uuid, end: PEMS.replace("*", f"mgem-{uuid}{end}")
    sh(f"touch {own} {' '.join(path(one, '-key.pem') for one in (dead, now, afar))}")
    sh(f"echo other > {path(afar, '.adding')}")
    sh("; ".join(f"cat /etc/machine-id > {path(one, '.adding')}" for one in (dead, now, copy)))
    used = next(iter(kept - {other, uuid}), None)
    if used:
        sh(f"cat /etc/machine-id > {path(used, '.adding')}")
    sh(f"touch -d -5min {PEMS}; touch {path(now, '.adding')}; chown dev: {PEMS}")
    os.symlink(HOME, "/home/alias")
    second = Helper("/home/alias")
    left = {os.path.basename(path)[5:41] for path in glob.glob(PEMS) if path.endswith(".pem") and "mgem-" in path}
    check("only the files of an Add that was killed here are gone the next time", left - kept, {copy, gone, now, afar})
    marks = {os.path.basename(path)[5:41] for path in glob.glob(PEMS.replace("*", "*.adding"))}
    check("with their marks", marks, {now, afar})
    check("what another program wrote stays", os.path.exists(own), True)
    whole = {uuid: len(glob.glob(PEMS.replace("*", f"mgem-{uuid}-*"))) for uuid in kept if uuid != other}
    check("and each VPN that was added has all of its own", set(whole.values()) <= {4}, True)
    linked = second.add("linked.ovpn", openvpn(1194))
    check("files by way of a link are known as its own", second.vpn(linked)["apart"], False)
    sh(f"nmcli con clone {linked} twin")
    second.end()
    second = Helper()
    check("also without the link", second.vpn(linked)["apart"], False)
    second.ask("remove", uuid=linked)
    check("and stay for a copy that names them by it", len(glob.glob(path(linked, "-*.pem"))), 4)
    alone = second.add("alone.ovpn", openvpn(1194))
    check("an Add that is done leaves no mark", os.path.exists(path(alone, ".adding")), False)
    second.ask("remove", uuid=alone)
    check("and its removal no file", glob.glob(path(alone, "*")), [])
    second.ask("look", path=given("late.ovpn", openvpn(1194)))
    sh("systemctl kill --signal=STOP NetworkManager")
    second.process.stdin.write((json.dumps({"id": 98, "do": "add", "name": "late"}) + "\n").encode())
    second.process.stdin.flush()
    second.until(lambda: any('"id": 98' in line for line in second.said), 40)
    sh("systemctl kill --signal=CONT NetworkManager")
    second.until(lambda: any(one["name"] == "late" for one in second.state["vpns"]), 10)
    late = next((one["uuid"] for one in second.state["vpns"] if one["name"] == "late"), "none")
    check("one that NetworkManager adds too late has its files", len(glob.glob(path(late, "-*.pem"))), 4)
    second.ask("look", path=given("lost.ovpn", openvpn(1194)))
    marks = set(glob.glob(path("*", ".adding")))
    sh("systemctl kill --signal=STOP NetworkManager")
    second.process.stdin.write((json.dumps({"id": 97, "do": "add", "name": "lost"}) + "\n").encode())
    second.process.stdin.flush()
    second.until(lambda: set(glob.glob(path("*", ".adding"))) > marks, 5)
    sh("systemctl kill --signal=KILL NetworkManager")
    second.until(lambda: any('"id": 97' in line for line in second.said), 10)
    check("an Add is answered when NetworkManager dies", any('"id": 97' in line for line in second.said), True)
    lost = [mark.removesuffix(".adding") for mark in set(glob.glob(path("*", ".adding"))) - marks]
    check("and its files stay until it is known what became of it",
          [len(glob.glob(f"{one}-*.pem")) for one in lost], [4])
    second.end()
    running.terminate()


def login():
    first = server(1194, "6", "--auth-user-pass-verify", f"{LAB}/check", "via-file", "--script-security", "2",
                   "--verify-client-cert", "none")
    helper = Helper()
    text = openvpn(1194, "auth-user-pass", ("ca:ca.crt", "tls-crypt:tc.key"))
    uuid = helper.add("pass.ovpn", text)
    check("and that it has no name yet", helper.vpn(uuid)["username"], "")
    helper.ask("change", uuid=uuid, username="ann")
    helper.until(lambda: helper.vpn(uuid)["username"] == "ann", 3)
    check("it is known to ask for a password", (helper.vpn(uuid)["login"], helper.vpn(uuid)["keep"]), (True, False))
    helper.ask("connect", uuid=uuid)
    helper.until(lambda: helper.asked)
    check("a password is asked for", helper.asked, {"uuid": uuid, "secret": "password", "again": False})
    helper.ask("answer", text="the wrong one")
    helper.until(lambda: helper.asked)
    check("after a wrong one it is asked for again", helper.asked and helper.asked["again"], True)
    helper.ask("answer", text="open sesame")
    helper.until(lambda: helper.vpn(uuid)["state"] == "up")
    check("the right one connects", helper.vpn(uuid)["state"], "up")
    held = sh("grep -rl 'open sesame' /etc/NetworkManager /run/NetworkManager /home/dev /run/user/1000", check=False)
    log = [line for line in sh("journalctl --no-pager").split("\n") if "open sesame" in line]
    commands = [path for path in glob.glob("/proc/[0-9]*/cmdline") if b"open sesame" in open(path, "rb").read()]
    check("the password is in no file, log or command", (held, log, commands), ("", [], []))
    helper.down(uuid)
    helper.failures.clear()
    helper.ask("connect", uuid=uuid)
    helper.until(lambda: helper.asked)
    helper.ask("answer", text=None)
    helper.until(lambda: helper.failures)
    check("giving up ends it", helper.failures, [{"uuid": uuid, "reason": "secrets"}])
    helper.failures.clear()
    helper.ask("change", uuid=uuid, keep=True)
    helper.until(lambda: helper.vpn(uuid)["keep"], 3)
    helper.ask("connect", uuid=uuid)
    helper.until(lambda: helper.asked)
    helper.ask("answer", text="open sesame")
    helper.until(lambda: helper.vpn(uuid)["state"] == "up")
    helper.down(uuid)
    helper.asked = None
    check("one that is kept is not asked for again", (helper.up(uuid), helper.asked), (True, None))
    helper.down(uuid)
    stored = f"/etc/NetworkManager/system-connections/pass.nmconnection"
    check("it is kept where only root can read", (oct(os.stat(stored).st_mode & 0o777),
                                                  "open sesame" in open(stored).read()),
          ("0o600", True))
    helper.ask("change", uuid=uuid, autoconnect=True)
    check("another change leaves it", "open sesame" in open(stored).read(), True)
    helper.ask("change", uuid=uuid, keep=False)
    check("and it can be forgotten", "open sesame" in open(stored).read(), False)
    first.terminate()
    first.wait()
    server(1194, "6")
    locked = helper.add("locked.ovpn", openvpn(1194, "", ("ca:ca.crt", "cert:client.crt", "key:locked.key",
                                                          "tls-crypt:tc.key")))
    helper.ask("connect", uuid=locked)
    helper.until(lambda: helper.asked)
    check("the password of a key is asked for", helper.asked and helper.asked["secret"], "cert-pass")
    helper.ask("answer", text="keypass")
    helper.until(lambda: helper.vpn(locked)["state"] == "up")
    check("and opens it", helper.vpn(locked)["state"], "up")
    helper.end()
    check("no answer has a password in it", [one for one in ("open sesame", "keypass") if one in "".join(helper.said)],
          [])


def make():
    servers = [server(1194, "6", "--push", "redirect-gateway def1 ipv6")]
    helper = Helper()
    typed = {"address": "10.9.0.2/24 fd09::2/64", "dns": " 10.9.0.1 ", "public": read("server.wgpub") + " ",
             "shared": read("shared"), "endpoint": "203.0.113.10:51820", "allowed": "0.0.0.0/0, ::/0", "keepalive": "25"}
    check("without a key nothing is made", helper.ask("make", kind="wireguard", name="x", given=typed).get("problem"),
          "key")
    first, second = (helper.ask("key", private=None).get("text") for _ in range(2))
    check("each new key is another", (len(first), first != second), (44, True))
    for wrong in ("nonsense", read("client.wg")[:-1], read("client.wg") + "\nPostUp = x", ""):
        check(f"{wrong[:8]!r} and so on is no key", helper.ask("key", private=wrong).get("problem"), "field")
    check("one that is given has the public key that wg says", helper.ask("key", private=read("client.wg")),
          {"text": read("client.wgpub")})
    for field, wrong in (("address", ""), ("address", "10.9.0.300"), ("dns", "a b"),
                         ("public", "x\nPostUp = touch /tmp/owned"),
                         ("shared", "short"), ("endpoint", "a b:1"), ("endpoint", "host:0"),
                         ("endpoint", "2001:db8::5:1"), ("endpoint", ""), ("allowed", "all"), ("keepalive", "-1")):
        check(f"{field} {wrong!r} is refused", helper.ask("make", kind="wireguard", name="x",
                                                          given={**typed, field: wrong}),
              {"problem": "field", "part": field})
    check("what is typed is understood", helper.ask("make", kind="wireguard", name="Made", given=typed)["everything"],
          True)
    uuid = helper.ask("add", name="Made")["uuid"]
    helper.until(lambda: helper.vpn(uuid))
    check("WireGuard that was made connects, with Tailscale inside", (helper.up(uuid), ways()), (True, "in in in in"))
    helper.down(uuid)
    parts = {"ca": "ca.crt", "cert": "client.crt", "key": "client.key", "guard": "tc.key"}
    paths = {name: given(file, read(file)) for name, file in parts.items()}
    typed = {"server": "203.0.113.10", "port": "1194", "protocol": "udp", "login": "certificate", "username": "",
             **paths, "guardkind": "tls-crypt"}
    for field, wrong in (("server", 'a" b'), ("server", "a\nup /tmp/x"), ("port", "70000"), ("ca", "/etc/passwd"),
                         ("cert", ""), ("key", "/nowhere"), ("login", "none")):
        check(f"{field} {wrong!r} is refused", helper.ask("make", kind="openvpn", name="x",
                                                          given={**typed, field: wrong}),
              {"problem": "field", "part": field})
    check("with a certificate no password is asked for",
          helper.ask("make", kind="openvpn", name="Made", given=typed)["login"], False)
    uuid = helper.ask("add", name="Made 2")["uuid"]
    helper.until(lambda: helper.vpn(uuid))
    check("OpenVPN that was made connects, with Tailscale inside", (helper.up(uuid), ways()), (True, "in in in in"))
    helper.down(uuid)
    both = {**typed, "login": "both", "username": "ann", "guardkind": "tls-auth"}
    check("with both one is", helper.ask("make", kind="openvpn", name="Both", given=both)["login"], True)
    uuid = helper.ask("add", name="Both")["uuid"]
    helper.until(lambda: helper.vpn(uuid))
    stored = sh("cat /etc/NetworkManager/system-connections/Both*")
    check("the name and the kind of login are kept",
          [one for one in ("username=ann", "connection-type=password-tls", "ta-dir=1") if one not in stored], [])
    check("no answer has a secret in it", [one for one in (read("client.wg"),
                                                           read("shared")) if one in "".join(helper.said)], [])
    helper.end()
    for one in servers:
        one.terminate()


world()
{"routes": routes, "files": files, "login": login, "make": make, "tight": tight, "windows": windows}[sys.argv[1]]()
sys.exit(failed)
