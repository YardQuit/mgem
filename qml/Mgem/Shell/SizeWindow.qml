// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Mgem.Files
import Mgem.Hyprland
import Mgem.Settings
import Mgem.Toolkit

/*!
    The small window that gives the window in use an exact size in pixels, of its contents or with its frame. It stays
    open and says which size the window got, since not every program takes any size.
*/
FrameWindow {
    id: win

    required property Settings settings
    /*! Whether something else needs the keyboard alone. The window then closes. */
    property bool quiet: false

    // The window that gets the size, as ExactSize has told of it, and its name.
    property var target: null
    property string name
    // What came of the last wish.
    property string said
    property bool framed: false
    // Whether the frame is around the window. Otherwise the program draws it, and there is nothing to choose.
    readonly property bool outside: target?.outside ?? false
    readonly property var size: {
        const wanted = [WindowSizes.pixels(across.text), WindowSizes.pixels(down.text)];
        return wanted.includes(null) ? null : wanted;
    }

    /*! Opens for the window in use. One that is open already stays with its window. */
    function ask() {
        if (visible || quiet || exact.busy)
            return;
        framed = settings.values.sizeFramed;
        said = "";
        exact.look("", framed);
    }

    function give() {
        if (size && target && !exact.busy)
            exact.give(target.address, size, framed && outside);
    }

    function measure(withFrame: bool) {
        framed = withFrame;
        said = "";
    }

    function fill(wanted: var) {
        across.text = wanted[0];
        down.text = wanted[1];
        across.takeFocus();
        across.select(across.text.length);
    }

    onQuietChanged: if (quiet) visible = false

    ExactSize {
        id: exact
        onTold: (found, said, done) => {
            const opens = !win.visible;
            // One that is asked for while the keyboard is needed elsewhere does not come later.
            if (opens && (!found || win.quiet))
                return;
            win.target = found;
            win.said = found ? said : qsTr("The window is gone.");
            if (!opens) {
                if (said)
                    win.settings.save(values => WindowSizes.kept(values, wished, win.framed));
                return;
            }
            win.name = titleOf(found.address);
            win.visible = true;
            win.fill([found.width, found.height]);
        }
    }

    visible: false
    title: qsTr("Window size")
    form: Frame.Accessory
    implicitWidth: pixels.snap(Theme.fontSize * 30)
    implicitHeight: pixels.snap(set.y + set.height + 18 + Theme.fontSize + 16)
    minimumSize: Qt.size(implicitWidth, implicitHeight)
    maximumSize: minimumSize
    onCloseRequested: visible = false
    onClosed: visible = false

    Shortcut { sequences: [StandardKey.Cancel]; onActivated: win.visible = false }

    Label {
        id: which
        x: 18
        y: 18
        width: parent.width - 36
        text: Listing.shown(win.name)
        elide: Text.ElideRight
        font.bold: true
    }

    component SizeBox: TextBox {
        width: win.pixels.snap(Theme.fontSize * 6)
        pixels: win.pixels
        onTypingChanged: if (typing) select(text.length)
        onAccepted: win.give()
    }

    SizeBox {
        id: across
        objectName: "across"
        x: 18
        y: win.pixels.snap(which.y + which.height + 12)
        label: qsTr("Width in pixels")
    }

    Label {
        id: by
        x: across.x + across.width + 10
        y: win.pixels.snap(across.y + (across.height - height) / 2)
        text: "x"
    }

    SizeBox {
        id: down
        objectName: "down"
        x: win.pixels.snap(by.x + by.width + 10)
        y: across.y
        label: qsTr("Height in pixels")
    }

    Label {
        x: down.x + down.width + 10
        y: by.y
        text: qsTr("pixels")
    }

    component Choice: Button {
        pixels: win.pixels
    }

    Flow {
        id: known
        x: 18
        y: win.pixels.snap(across.y + across.height + 14)
        width: parent.width - 36
        spacing: 8

        Repeater {
            model: WindowSizes.all(win.settings.values)

            Choice {
                required property string modelData
                readonly property var size: WindowSizes.parsed(modelData)
                text: WindowSizes.spoken(size)
                checked: win.size?.join("x") === modelData
                onClicked: win.fill(size)
            }
        }
    }

    Row {
        id: measured
        x: 18
        y: win.pixels.snap(known.y + known.height + 18)
        spacing: 8

        Choice { text: qsTr("Content"); enabled: win.outside; checked: enabled && !win.framed; onClicked: win.measure(false) }
        Choice { text: qsTr("With frame"); enabled: win.outside; checked: !enabled || win.framed; onClicked: win.measure(true) }
    }

    Label {
        id: words
        x: 18
        y: win.pixels.snap(measured.y + measured.height + 12)
        width: parent.width - 36
        // Room for the longest, so that the buttons stay where they are.
        height: win.pixels.snap(lines.height * 6)
        wrapMode: Text.Wrap
        text: !win.size ? qsTr("Whole numbers from %1 to %2.").arg(WindowSizes.least).arg(WindowSizes.largest)
            : win.said ? win.said
            : !win.outside ? qsTr("This window draws its title bar itself, so the size is always with that.")
            : win.framed ? qsTr("The title bar and the frame are counted, so the content gets smaller.")
            : qsTr("Content is what the program draws, and what a recording of a window has.")
    }

    FontMetrics { id: lines; font: words.font }

    Button {
        id: restore
        x: 21
        y: set.y
        text: qsTr("Put back")
        enabled: (win.target?.back ?? false) && !exact.busy
        pixels: win.pixels
        onClicked: exact.back(win.target.address, win.framed && win.outside)
    }

    Button {
        id: set
        x: win.pixels.snap(parent.width - width - 21)
        y: win.pixels.snap(words.y + words.height + 12)
        text: qsTr("Set size")
        primary: true
        enabled: win.size !== null && win.target !== null
        pixels: win.pixels
        onClicked: win.give()
    }
}
