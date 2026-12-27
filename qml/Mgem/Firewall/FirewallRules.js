// SPDX-License-Identifier: GPL-3.0-or-later
// What the Firewall window shows of a zone of firewalld.
.pragma library

/**
 * Returns the zone that counts: the usual one when it is in use or none is, else the first in
 * use. \a active is what firewalld says, zones by name, each with its \c interfaces.
 */
function zoneOf(usual, active) {
    const used = Object.keys(active).filter(name => (active[name].interfaces ?? []).length > 0).sort();
    return used.length === 0 || used.includes(usual) ? usual : used[0];
}

/** Returns what a zone is for: its connections and the addresses it has. */
function usesOf(zone) {
    return (zone?.interfaces ?? []).concat(zone?.sources ?? []).join(", ");
}

/**
 * Returns the list for the window, from all \a services and the settings of a zone, \a now and
 * for \a later: what is allowed in either first, then the rest. Each has a \c value,
 * "port:22/tcp" or "service:ssh", whether it is allowed \c now and \c later, and what PickList shows.
 */
function items(services, now, later) {
    const byName = (a, b) => a.toLowerCase() < b.toLowerCase() ? -1 : 1;
    const ports = settings => (settings.ports ?? []).map(([port, protocol]) => `${port}/${protocol}`);
    const item = (value, name, isNow, isLater) => ({ value, name, now: isNow, later: isLater, marked: isNow,
        detail: isNow && isLater ? "Allowed" : isNow ? "Allowed until a restart" : isLater ? "Allowed after a restart" : "" });
    const all = list => [...new Set(list)].sort(byName);
    const nowServices = now.services ?? [], laterServices = later.services ?? [], nowPorts = ports(now), laterPorts = ports(later);
    const allowed = all(nowServices.concat(laterServices));
    return all(nowPorts.concat(laterPorts)).map(port => item("port:" + port, `Port ${port.replace("/", " (")})`, nowPorts.includes(port), laterPorts.includes(port)))
        .concat(allowed.map(name => item("service:" + name, name, nowServices.includes(name), laterServices.includes(name))),
            services.filter(name => !allowed.includes(name)).sort(byName).map(name => item("service:" + name, name, false, false)));
}

/** Returns a value of the list in parts: the \c kind and the arguments that firewalld wants for it. */
function parts(value) {
    const port = /^port:([0-9]+(?:-[0-9]+)?)\/([a-z]+)$/.exec(value);
    return port ? { kind: "Port", given: [port[1], port[2]] }
        : value.startsWith("service:") ? { kind: "Service", given: [value.slice(8)] } : null;
}

/** Returns what else a zone lets in that the list does not show, \a now or \a later, as a sentence, or an empty text. */
function beyond(now, later) {
    const both = [now, later ?? {}];
    return both.some(settings => settings.target === "ACCEPT") ? "This zone lets everything in."
        : both.some(settings => settings.masquerade || ["rules_str", "forward_ports", "protocols", "source_ports"].some(name => (settings[name] ?? []).length > 0))
            ? "This zone has more rules than are shown here." : "";
}

/**
 * Returns the ports of a service as a text, the open range of the zone that lets them in without
 * it, as \c through, or an empty text, whether that is so for a part of them only, \c partly, and
 * whether the service opens \c more than ports.
 */
function reach(service, zone) {
    const range = text => text.split("-").map(Number);
    const holds = ([open, protocol], [port, other]) => protocol === other && range(open)[0] <= range(port)[0]
        && (range(open)[1] ?? range(open)[0]) >= (range(port)[1] ?? range(port)[0]);
    const ports = service.ports ?? [];
    const covering = ports.map(port => (zone.ports ?? []).find(open => holds(open, port))).filter(open => open);
    return { ports: ports.map(([port, protocol]) => `${port}/${protocol}`).join(", "),
        through: [...new Set(covering.map(([port]) => port))].join(", "), partly: covering.length < ports.length,
        more: ["includes", "protocols", "source_ports"].some(name => (service[name] ?? []).length > 0) };
}
