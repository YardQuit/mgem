// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Io
import Mgem.System
import "UserRules.js" as Rules

/*! The accounts of the people who use the computer, through AccountsService. */
Scope {
    id: accounts

    /*! The accounts, as UserRules.account returns them, by name. */
    property var list: []
    /*! The name of the account in use. */
    property string own
    readonly property alias busy: bus.busy
    /*! Whether the accounts were read. */
    property bool known: false
    /*! Why something was not done, or empty. */
    property string trouble

    /*! An account was made. */
    signal made(path: string)
    /*! A password was changed. */
    signal passwordSet

    readonly property string name: "org.freedesktop.Accounts"
    readonly property string path: "/org/freedesktop/Accounts"

    /*! Reads the accounts again. */
    function read(then: var) {
        ask(path, name, "ListCachedUsers", "", [], ([paths]) => {
            const found = [];
            let left = paths.length;
            const done = () => {
                list = found.filter(one => !one.system).sort((a, b) => a.name < b.name ? -1 : 1);
                known = true;
                if (then)
                    then();
            };
            if (left === 0)
                done();
            for (const one of paths)
                bus.call(name, one, "org.freedesktop.DBus.Properties", "GetAll", "s", [name + ".User"], result => {
                    if (result)
                        found.push(Rules.account(one, result[0]));
                    if (--left === 0)
                        done();
                });
        });
    }

    /*! Makes an account, which cannot log in before it has a password. */
    function add(user: string) {
        ask(path, name, "CreateUser", "ssi", [user, "", 0], ([place]) => read(() => made(place)));
    }

    /*! Removes an account. Its files stay. */
    function remove(account: var) {
        ask(path, name, "DeleteUser", "xb", [account.id, false], () => read(null));
    }

    function setAdmin(account: var, admin: bool) {
        ask(account.path, name + ".User", "SetAccountType", "i", [admin ? 1 : 0], () => read(null));
    }

    function setPassword(account: var, password: string) {
        ask(account.path, name + ".User", "SetPassword", "ss", [{ crypt: password }, ""], () => {
            passwordSet();
            read(null);
        });
    }

    function ask(path: string, iface: string, method: string, signature: string, given: var, then: var) {
        trouble = "";
        bus.call(name, path, iface, method, signature, given, (result, error) => {
            if (!error)
                then(result);
            else
                trouble = /PermissionDenied|NotAuthorized|AccessDenied/.test(error.name) ? qsTr("Without the password this cannot be done.")
                    : /ServiceUnknown|NameHasNoOwner/.test(error.name) ? qsTr("accountsservice is not installed.")
                    : error.message.split("\n")[0].slice(0, 200);
        });
    }

    Component.onCompleted: read(null)

    Bus { id: bus }

    Process {
        command: ["id", "-un"]
        running: true
        stdout: StdioCollector { onStreamFinished: accounts.own = text.trim() }
    }
}
