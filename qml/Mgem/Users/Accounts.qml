// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Io
import Mgem.Pictures
import Mgem.System
import Mgem.Toolkit
import "UserRules.js" as Rules

/*! The accounts of the people who use the computer, through AccountsService. */
Scope {
    id: accounts

    /*! The accounts, as UserRules.account returns them, each with the names of its \c groups. The one in use is the first. */
    property var list: []
    /*! The name of the account in use. */
    property string own
    readonly property bool busy: bus.busy || maker.running || system.running || root.running || seen.running
    /*! The groups a person can be put in, as UserRules.groups returns them. */
    property var groups: []
    /*! The shells that can be logged in with. */
    property var shells: []
    /*! The numbers of the accounts that are logged in now. */
    property var active: []
    /*! The pictures by login name, as Faces.icon takes them. They come after the list. */
    readonly property alias faces: pictures.faces
    /*! Whether the accounts were read. */
    property bool known: false
    /*! Why something was not done, or empty. */
    property string trouble

    /*! An account was made. */
    signal made(path: string)
    /*! Something of an account was changed, with \a words that say so. */
    signal changed(words: string)
    /*! An account was removed. */
    signal removed

    readonly property string name: "org.freedesktop.Accounts"
    readonly property string path: "/org/freedesktop/Accounts"

    /*! Reads everything again. */
    function read(then: var) {
        thens.push(then);
        system.running = true;
    }

    property var thens: []
    function readList() {
        const waiting = thens;
        thens = [];
        ask(path, name, "ListCachedUsers", "", [], ([paths]) => {
            const found = [];
            let left = paths.length;
            const done = () => {
                list = Rules.sorted(found.filter(one => !one.system), own);
                known = true;
                pictures.read();
                for (const then of waiting)
                    then?.();
            };
            if (left === 0)
                done();
            for (const one of paths)
                bus.call(name, one, "org.freedesktop.DBus.Properties", "GetAll", "s", [name + ".User"], result => {
                    if (result) {
                        const account = Rules.account(one, result[0]);
                        account.groups = groups.filter(group => group.members.includes(account.name)).map(group => group.name);
                        found.push(account);
                    }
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
                    root.run(["user-groups", person.name, /\d+$/.exec(place)[0], ...person.groups],
                        why => done(why && qsTr("The account is made, but was not put in the groups.")));
                }
            });
        });
    }

    /*! Removes an account. Its files stay. */
    function remove(account: var) {
        change("user-remove", account, [], () => !list.some(one => one.path === account.path), removed);
    }

    function setAdmin(account: var, admin: bool) {
        if (admin)
            ask(account.path, name + ".User", "SetAccountType", "i", [1], () => read(null));
        else
            change("user-standard", account, [], () => !now(account).admin,
                () => changed(qsTr("This account is no administrator any more.")));
    }

    /*! Locks the password of an account, or lets it work again. */
    function setLocked(account: var, locked: bool) {
        change(locked ? "user-lock" : "user-unlock", account, [], () => now(account).locked === locked,
            () => changed(locked ? qsTr("The account is locked.") : qsTr("The password works again.")));
    }

    /*! Gives an account another of the \l shells. */
    function setShell(account: var, shell: string) {
        change("user-shell", account, [shell], () => now(account).shell === shell,
            () => changed(qsTr("The shell is changed, from the next login on.")));
    }

    /*! Puts an account in groups and takes it out of others, by what UserRules.groupChanges returns. */
    function setGroups(account: var, changes: var) {
        const isIn = name => now(account).groups.includes(name);
        change("user-groups", account, changes, () => changes.every(one => one.startsWith("-") ? !isIn(one.slice(1)) : isIn(one)),
            () => changed(qsTr("The groups are changed, from the next login on.")));
    }

    /*! Gives an account one of the drawings of Faces.js as its picture, or the letters with an empty \a name. */
    function setDrawing(account: var, name: string) {
        trouble = "";
        maker.account = account;
        if (name === "")
            setIcon("");
        else
            maker.draw(name, Drawings.svg("face-" + name, 192, 1, "", { ink: Theme.ink, paper: Theme.paper, accent: Theme.accent,
                onaccent: Theme.accentInk }));
    }

    /*! Gives an account a \a square of the picture at \a uri, as FaceMaker takes it. */
    function setPicture(account: var, uri: string, square: var) {
        trouble = "";
        maker.account = account;
        maker.cut(uri, square);
    }

    function setIcon(path: string) {
        ask(maker.account.path, name + ".User", "SetIconFile", "s", [path], () => {
            changed(qsTr("The picture is changed."));
            read(null);
        });
    }

    // Has mgem-service change an account as root, and calls "then" once "seen" says that it is so. AccountsService notices
    // what others change after half a second.
    function change(what: string, account: var, more: var, isSo: var, then: var) {
        trouble = "";
        root.run([what, account.name, account.id, ...more], why => {
            if (why) {
                read(() => trouble = why);
                return;
            }
            seen.look(isSo, then);
        });
    }

    // What is known by now of an account that was looked at before.
    function now(account: var): var {
        return list.find(one => one.path === account.path) ?? account;
    }

    /*! Gives an account another full name, or none with an empty text. */
    function setReal(account: var, real: string) {
        ask(account.path, name + ".User", "SetRealName", "s", [real], () => {
            changed(qsTr("The full name is changed."));
            read(null);
        });
    }

    function setPassword(account: var, password: string) {
        ask(account.path, name + ".User", "SetPassword", "ss", [{ crypt: password }, ""], () => {
            changed(qsTr("The password is changed."));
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

    FaceReader { id: pictures; names: accounts.list.map(one => one.name) }

    FaceMaker {
        id: maker
        property var account
        onMade: path => accounts.setIcon(path)
        onFailed: words => accounts.trouble = words
    }

    // mgem-service, after an administrator's password.
    Process {
        id: root
        property var then: null
        function run(words: var, then: var) {
            root.then = then;
            exec(["pkexec", "/usr/libexec/mgem-service", ...words]);
        }
        stderr: StdioCollector { id: errors }
        onExited: code => {
            const next = then;
            // It can know a password.
            then = null;
            // 126 is for a prompt that was closed, 127 for a refusal.
            next(code === 0 ? "" : code === 126 || code === 127 ? qsTr("Without the password this cannot be done.")
                : (errors.text.trim().split("\n").pop() || qsTr("It could not be changed")) + ".");
        }
    }

    Timer {
        id: seen
        property var isSo
        property var then
        property int left
        function look(isSo: var, then: var) {
            seen.isSo = isSo;
            seen.then = then;
            left = 10;
            accounts.read(again);
        }
        function again() {
            if (!isSo() && --left > 0)
                start();
            else
                then();
        }
        interval: 300
        onTriggered: accounts.read(again)
    }

    Process {
        id: system
        // A sign that is in none of these parts them.
        command: ["sh", "-c", `part() { printf '\\036'; }
            getent group; part; getent passwd; part
            while IFS= read -r shell; do [ -f "$shell" ] && [ -x "$shell" ] && echo "$shell"; done < /etc/shells; part
            loginctl list-users --no-legend 2> /dev/null; part; id -un`]
        stdout: StdioCollector {
            onStreamFinished: {
                const [groups, people, shells, active, own] = text.split("\x1e");
                accounts.groups = Rules.groups(groups, people);
                accounts.shells = shells.trim().split("\n");
                accounts.active = active.split("\n").map(line => parseInt(line));
                accounts.own = own.trim();
                accounts.readList();
            }
        }
    }
}
