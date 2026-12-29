// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Io
import Mgem.Files
import "VpnRules.js" as Rules

/*! The VPNs that NetworkManager has, by vpn.py, which says what can be asked and what each VPN has. */
Scope {
    id: vpns

    /*! Whether it is known by now what there is. */
    property bool known: false
    /*! Whether NetworkManager answers. */
    property bool present: false
    /*! The VPNs, as VpnRules.sorted returns them, each also with \c shown, its name as it can be shown. */
    property var list: []
    /*! Whether VPNs of the kind OpenVPN can be used. */
    property bool hasOpenvpn: false
    /*! Empty where Tailscale is not installed, "exit" while an exit node of it takes everything, or "beside". */
    property string tailscale
    /*! What is asked for now, with the \c uuid of the VPN, the \c secret and whether it is \c again, or null. */
    property var question: null
    /*! Whether something was asked for and is not answered yet. */
    readonly property bool busy: Object.keys(waiting).length > 0

    /*! A VPN did not connect, or was cut off, for a \a reason. */
    signal failed(uuid: string, reason: string)

    property var waiting: ({})
    property int count: 0

    function find(uuid: string): var {
        return list.find(vpn => vpn.uuid === uuid) ?? null;
    }

    /*!
        Asks for something, with \a more that it needs, and calls \a then with the answer, which has a \c problem when
        it was not done.
    */
    function ask(what: string, more: var, then: var) {
        if (!helper.running) {
            then({ problem: "broken" });
            return;
        }
        const id = ++count;
        waiting = Object.assign({}, waiting, { [id]: then });
        helper.write(JSON.stringify(Object.assign({ id: id, do: what }, more)) + "\n");
    }

    function finish(id: var, answer: var) {
        const then = waiting[id], left = Object.assign({}, waiting);
        delete left[id];
        waiting = left;
        then?.(answer);
    }

    function hear(told: var) {
        if ("state" in told) {
            const state = told.state;
            known = true;
            present = state?.running ?? false;
            hasOpenvpn = state?.openvpn ?? false;
            tailscale = state?.tailscale ?? "";
            list = Rules.sorted((present ? state.vpns : [])
                .map(vpn => Object.assign({ shown: Listing.shown(vpn.name) }, vpn)));
        } else if ("asked" in told) {
            question = told.asked;
        } else if (told.failed) {
            failed(told.failed.uuid, told.failed.reason);
        } else {
            finish(told.id, told);
        }
    }

    Process {
        id: helper
        running: true
        command: ["/usr/bin/python3", "-I", "-X", "utf8", Listing.pathOf(Qt.resolvedUrl("vpn.py").toString())]
        stdinEnabled: true
        stdout: SplitParser { onRead: line => vpns.hear(JSON.parse(line)) }
        stderr: SplitParser { onRead: line => console.warn(line) }
        // Without Python or what it needs nothing is heard of it.
        onRunningChanged: {
            if (running)
                return;
            vpns.known = true;
            vpns.present = false;
            vpns.list = [];
            vpns.question = null;
            for (const id of Object.keys(vpns.waiting))
                vpns.finish(id, { problem: "broken" });
        }
    }
}
