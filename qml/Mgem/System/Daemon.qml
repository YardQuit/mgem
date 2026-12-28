// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell

/*!
    One of systemd's services on the bus, such as timedated, whose properties are read and whose methods
    are called. Nothing is asked until it is wanted. A change may need a password.
*/
Scope {
    id: daemon

    /*! The name of the service, which its interface has too. */
    required property string name
    /*! The path of its object. */
    required property string path
    /*! Whether it is wanted. It is read each time it comes to be. */
    property bool whole: false
    /*! Why something was not done, or empty. */
    property string trouble
    readonly property bool busy: line.item?.busy ?? false
    /*! Whether it has been wanted. The helper stays from then on, so that polkit remembers the password for a while. */
    property bool begun: false

    /*! Its properties, by name, as they were just read. */
    signal told(properties: var)
    /*! A method has been answered, with a result or with a refusal. */
    signal answered

    onWholeChanged: {
        if (!whole)
            return;
        begun = true;
        look();
    }

    /*! Reads the properties. */
    function look() {
        line.item.call(name, path, "org.freedesktop.DBus.Properties", "GetAll", "s", [name], (result, error) => {
            if (error)
                trouble = line.item.reason(error);
            else
                told(result[0]);
        });
    }

    /*! Calls a method with arguments of this D-Bus \a signature, unless something is on its way. */
    function ask(method: string, signature: string, given: var) {
        if (!begun || busy)
            return;
        trouble = "";
        line.item.call(name, path, name, method, signature, given, (result, error) => {
            if (error)
                trouble = line.item.reason(error);
            look();
            answered();
        });
    }

    LazyLoader {
        id: line
        active: daemon.begun
        Bus {}
    }
}
