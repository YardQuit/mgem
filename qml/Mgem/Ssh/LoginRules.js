// SPDX-License-Identifier: GPL-3.0-or-later
// Who may log in by SSH and with what, as mgem-service writes it to /etc/mgem/ssh.
.pragma library

/**
 * Returns the choices in \a text: whether \c root may log in, with a key, and whether \c passwords
 * are taken. One is null when it was never made here, and the system decides.
 */
function read(text) {
    const value = name => (text.match(new RegExp("^" + name + " (\\S+)$", "m")) ?? [])[1];
    const known = word => word === undefined ? null : word !== "no";
    return { root: known(value("PermitRootLogin")), passwords: known(value("PasswordAuthentication")) };
}
