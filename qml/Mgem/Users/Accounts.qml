// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Io
import Mgem.Pictures
import Mgem.System
import Mgem.Toolkit
import "UserRules.js" as Rules

/*!
    The accounts of the people who use the computer, as AccountsService knows them. What needs an administrator is done
    by mgem-service, which asks for the password each time. AccountsService itself would have polkit remember it for as
    long as the helper of \l Bus runs, and that takes what any program of the person writes to it.
*/
Scope {
    id: accounts

    /*!
        The accounts, as UserRules.account returns them, each with the names of its \c groups. The one in use is the
        first.
    */
    property var list: []
    /*! The name of the account in use. */
    property string own
    readonly property bool busy: bus.busy || maker.running || system.running || root.running || seen.running
    /*! The groups a person can be put in, as UserRules.groups returns them. */
    property var groups: []
    /*! The groups that give power over the computer, as UserRules.powers returns them. */
    property var powers: Rules.powers("")
    /*! The shells that can be logged in with. */
    property var shells: []
    /*! The numbers of the accounts that are logged in now. */
    property var active: []
    /*! The pictures by username, as Faces.icon takes them. They come after the list. */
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
                pictures.read(list.map(one => one.name));
                for (const then of waiting)
                    then?.();
            };
            if (left === 0)
                done();
            for (const one of paths)
                bus.call(name, one, "org.freedesktop.DBus.Properties", "GetAll", "s", [name + ".User"],
                        (result, error) => {
                    if (result) {
                        const account = Rules.account(one, result[0]);
                        account.groups = groups.filter(group => group.members.includes(account.name))
                            .map(group => group.name);
                        found.push(account);
                    } else if (/NoReply/.test(error.name)) {
                        trouble = bus.reason(error);
                    }
                    if (--left === 0)
                        done();
                }, 10);
        }, 10);
    }

    /*!
        Makes an account from its \c name, \c real name and \c password, whether it is an \c admin,
        and the \c groups it is put in. What fails after the account is there leaves it there, and \l trouble says so.
    */
    function add(person: var) {
        trouble = "";
        const kind = person.admin ? "admin" : "standard";
        root.run(["user-add", person.name, kind, ...person.groups, "--", person.real], why => read(() => {
            const it = list.find(one => one.name === person.name);
            // What is told by whoever hears of it comes before why something was not done.
            if (it)
                made(it.path);
            trouble = why;
        }), person.password);
    }

    /*! Removes an account. Its files stay. */
    function remove(account: var) {
        change("user-remove", account, [], () => !list.some(one => one.path === account.path), removed);
    }

    function setAdmin(account: var, admin: bool) {
        if (admin)
            change("user-admin", account, [], () => now(account).admin,
                () => changed(qsTr("This account is an administrator now.")));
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
        const isSo = one => one.startsWith("-") ? !isIn(one.slice(1)) : isIn(one);
        change("user-groups", account, changes, () => changes.every(isSo),
            () => changed(qsTr("The groups are changed, from the next login on.")));
    }

    /*! Gives an account one of the drawings of Faces.js as its picture, or the letters with an empty \a name. */
    function setDrawing(account: var, name: string) {
        trouble = "";
        maker.account = account;
        if (name === "")
            setIcon("");
        else
            maker.draw(name, Drawings.svg("face-" + name, 192, 1, "",
                { ink: Theme.ink, paper: Theme.paper, accent: Theme.accent, onaccent: Theme.accentInk }));
    }

    /*! Gives an account a \a square of the picture at \a uri, as FaceMaker takes it. */
    function setPicture(account: var, uri: string, square: var) {
        trouble = "";
        maker.account = account;
        maker.cut(uri, square);
    }

    function setIcon(path: string) {
        const done = () => changed(qsTr("The picture is changed."));
        if (maker.account.name === own)
            setOwn("SetIconFile", path, done);
        else
            change("user-picture", maker.account, [], () => true, done, { file: path || "/dev/null" });
    }

    // Changes something of one's own that needs no administrator.
    function setOwn(method: string, value: string, then: var) {
        ask(list.find(one => one.name === own).path, name + ".User", method, "s", [value], () => {
            then();
            read(null);
        }, 60);
    }

    // Has mgem-service change an account as root, and calls "then" once "seen" says that it is so. AccountsService
    // notices what others change after half a second. The "input" is as Process "root" takes it.
    function change(what: string, account: var, more: var, isSo: var, then: var, input = "") {
        trouble = "";
        root.run([what, account.name, account.id, ...more], why => {
            if (why) {
                read(() => trouble = why);
                return;
            }
            seen.look(isSo, then);
        }, input);
    }

    // What is known by now of an account that was looked at before.
    function now(account: var): var {
        return list.find(one => one.path === account.path) ?? account;
    }

    /*! Gives an account another full name, or none with an empty text. */
    function setReal(account: var, real: string) {
        const done = () => changed(qsTr("The full name is changed."));
        if (account.name === own)
            setOwn("SetRealName", real, done);
        else
            change("user-name", account, [real], () => now(account).real === real, done);
    }

    /*! Gives somebody else's account another password. */
    function setPassword(account: var, password: string) {
        change("user-password", account, [], () => now(account).password === 0 && !now(account).locked,
            () => changed(qsTr("The password is changed.")), password);
    }

    function ask(path: string, iface: string, method: string, signature: string, given: var, then: var, limit: int) {
        trouble = "";
        bus.call(name, path, iface, method, signature, given, (result, error) => {
            if (!error)
                then(result);
            else
                trouble = /ServiceUnknown|NameHasNoOwner/.test(error.name) ? qsTr("accountsservice is not installed.")
                    : bus.reason(error);
        }, limit);
    }

    Component.onCompleted: read(null)

    Bus { id: bus }

    FaceReader { id: pictures }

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
        property string typed
        // Its input is a text, such as a password, or what is in a "file".
        function run(words: var, then: var, input: var) {
            const all = ["pkexec", "/usr/libexec/mgem-service", ...words];
            root.then = then;
            typed = input?.file ? "" : input ?? "";
            stdinEnabled = true;
            // The file is read with the person's own rights, and to its end before anything is asked: what another
            // program writes to it meanwhile is not taken. A variable cannot hold every byte.
            exec(input?.file ? ["sh", "-c", 'bytes=$(base64 -- "$1") || exit; shift; echo "$bytes" | base64 -d | "$@"',
                "sh", input.file, ...all] : all);
        }
        onStarted: {
            if (typed !== "")
                write(typed + "\n");
            typed = "";
            stdinEnabled = false;
        }
        stderr: StdioCollector { id: errors }
        onExited: code => {
            const next = then;
            // They can know a password.
            then = null;
            typed = "";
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
            /usr/libexec/mgem-service shells; part
            /usr/libexec/mgem-service groups; part
            loginctl list-users --no-legend 2> /dev/null; part; id -un`]
        stdout: StdioCollector {
            onStreamFinished: {
                const [groups, people, shells, powers, active, own] = text.split("\x1e");
                accounts.powers = Rules.powers(powers);
                accounts.groups = Rules.groups(groups, people, accounts.powers);
                accounts.shells = shells.split("\n").filter(shell => shell !== "");
                accounts.active = active.split("\n").map(line => parseInt(line));
                accounts.own = own.trim();
                accounts.readList();
            }
        }
    }
}
