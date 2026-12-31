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
    readonly property bool busy: bus.busy || joining.running
    /*! The groups a person can be put in, as UserRules.groups returns them. */
    property var groups: []
    /*! Whether the accounts were read. */
    property bool known: false
    /*! Why something was not done, or empty. */
    property string trouble

    /*! An account was made. */
    signal made(path: string)
    /*! A full name was changed. */
    signal renamed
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

    /*!
        Makes an account from its \c name, \c real name and \c password, whether it is an \c admin,
        and the \c groups it is put in. What fails after the account is there leaves it there.
    */
    function add(person: var) {
        ask(path, name, "CreateUser", "ssi", [person.name, person.real, person.admin ? 1 : 0], ([place]) => {
            // Reading clears what was said before, so this comes after it.
            const done = why => read(() => {
                made(place);
                trouble = why;
            });
            bus.call(name, place, name + ".User", "SetPassword", "ss", [{ crypt: person.password }, ""], (result, error) => {
                if (error) {
                    done(person.groups.length > 0 ? qsTr("The account is made, but has no password yet and is not in the groups.")
                        : qsTr("The account is made, but has no password yet."));
                } else if (person.groups.length === 0) {
                    done("");
                } else {
                    joining.then = done;
                    joining.exec(["pkexec", "/usr/libexec/mgem-service", "user-groups", person.name, ...person.groups]);
                }
            });
        });
    }

    /*! Removes an account. Its files stay. */
    function remove(account: var) {
        ask(path, name, "DeleteUser", "xb", [account.id, false], () => read(null));
    }

    function setAdmin(account: var, admin: bool) {
        ask(account.path, name + ".User", "SetAccountType", "i", [admin ? 1 : 0], () => read(null));
    }

    /*! Gives an account another full name, or none with an empty text. */
    function setReal(account: var, real: string) {
        ask(account.path, name + ".User", "SetRealName", "s", [real], () => {
            renamed();
            read(null);
        });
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
                trouble = /ServiceUnknown|NameHasNoOwner/.test(error.name) ? qsTr("accountsservice is not installed.")
                    : bus.reason(error);
        });
    }

    Component.onCompleted: read(null)

    Bus { id: bus }

    Process {
        id: joining
        property var then: null
        onExited: code => {
            const next = then;
            // It knows the password.
            then = null;
            next(code === 0 ? "" : qsTr("The account is made, but was not put in the groups."));
        }
    }

    Process {
        command: ["sh", "-c", "getent group; echo; getent passwd"]
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                const [groups, people] = text.split("\n\n");
                accounts.groups = Rules.groups(groups, people ?? "");
            }
        }
    }

    Process {
        command: ["id", "-un"]
        running: true
        stdout: StdioCollector { onStreamFinished: accounts.own = text.trim() }
    }
}
