// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick

/*! A button that shows what is chosen of a few things, and opens a menu above it to choose another. */
Button {
    id: button

    /*! The names of what there is to choose. */
    property var options: []
    /*! The place of the one that is chosen. */
    property int current: 0
    /*! The number of options above a line that parts the menu, or 0 for no line. */
    property int parting: 0
    /*! Whether the menu is open. */
    readonly property alias open: menu.visible

    /*! Another one was asked for. */
    signal chosen(place: int)

    text: (options[current] ?? "") + "  v"
    checked: open
    onClicked: {
        // The menu has its height before it is shown.
        menu.openAt(button, 0, -(menu.implicitHeight - 2 * menu.room) - 2);
    }

    LineMenu {
        id: menu
        maximumWidth: button.pixels.snap(Theme.fontSize * 40)
        lines: {
            const all = button.options.map((name, place) => ({ text: name, checked: place === button.current,
                run: () => button.chosen(place) }));
            if (button.parting > 0)
                all.splice(button.parting, 0, { line: true });
            return all;
        }
    }
}
