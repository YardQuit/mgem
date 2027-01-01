// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Mgem.Region
import Mgem.Settings
import Mgem.Shell
import Mgem.Toolkit

/*! Where the parts of the menu bar stand, and what it shows beside the menus. */
Page {
    id: page

    /*! The applets that are installed, by the names of their folders, as AppletList has them. */
    property var applets: []

    /*! The programs that run or have run in the background, as SeenPrograms has them. */
    property var background: []

    /*! How wide the page is with its boxes side by side. */
    readonly property real wanted: boxes.wanted

    /*! The clock's own settings, on their page, were asked for. */
    signal clockRequested

    title: qsTr("Menu bar")
    words: qsTr("top panel hide show move order zone left centre right")

    // MGEM's own parts: what each is called on its chip and among what a search finds, and other words for it.
    readonly property var parts: ({
        workspaces: [qsTr("Workspaces"), qsTr("Workspaces"), qsTr("numbers desktops")],
        windows: [qsTr("Windows"), qsTr("Windows in the menu bar"), qsTr("list of open windows switch taskbar")],
        notices: [qsTr("Notices"), qsTr("Notices in the menu bar"), qsTr("bell notifications unread")],
        layout: [qsTr("Keyboard layout"), qsTr("Keyboard layout"), qsTr("menu bar")],
        vpn: [qsTr("VPN"), qsTr("VPN in the menu bar"), qsTr("tunnel network")],
        bluetooth: [qsTr("Bluetooth"), qsTr("Bluetooth in the menu bar"), qsTr("headphones speaker device")],
        network: [qsTr("Network"), qsTr("Network in the menu bar"), qsTr("wifi wi-fi cable address")],
        volume: [qsTr("Volume"), qsTr("Volume in the menu bar"), qsTr("sound speaker")],
        battery: [qsTr("Battery"), qsTr("Battery in the menu bar"), qsTr("power charge")],
        clock: [qsTr("Clock"), qsTr("Clock in the menu bar"), qsTr("time date")],
        awake: [qsTr("Stay awake"), qsTr("Stay awake in the menu bar"), qsTr("sleep")],
        background: [qsTr("Background"), qsTr("Programs in the background"), qsTr("menu bar icons tray steam discord")]
    })
    readonly property var barLayout: Look.barLayout(values, applets)

    function described(part: string): var {
        if (Look.isGap(part))
            return [qsTr("Gap"), qsTr("Gap in the menu bar"), ""];
        const applet = part.slice(7);
        return parts[part] ?? [applet, qsTr("%1 applet").arg(applet), qsTr("menu bar applet")];
    }

    function move(part: string, zone: string, before: string) {
        changed({ barParts: Look.withZone(values, applets, part, zone, before) });
    }

    // Gaps are found by the line that adds them.
    spots: [].concat(...boxes.zones.map(zone => barLayout[zone])).filter(part => !Look.isGap(part))
        .map(part => ({ name: described(part)[1],
            words: described(part)[2], item: boxes, prepare: () => boxes.select(part) }))

    // A new gap stands before the chosen part, or at the right when that is not shown, and is chosen itself.
    function addGap() {
        const name = Look.newGap(values), shown = boxes.zone !== "hidden";
        move(name, shown ? boxes.zone : "right", shown ? boxes.selected : "");
        boxes.select(name);
    }

    // The bar as it will be, with something in each part. It is drawn smaller where the page is too narrow for it.
    Item {
        width: page.width
        height: page.pixels.snap(sample.height * sample.scale) + 2 * page.pixels.line
        clip: true

        MenuBar {
            id: sample
            objectName: "sample"

            readonly property real room: parent.width - 2 * page.pixels.line
            readonly property date now: new Date()

            x: page.pixels.line
            y: page.pixels.line
            width: Math.max(room, needed + 2 * iconCell + 4 * Theme.fontSize)
            height: implicitHeight
            scale: room / width
            transformOrigin: Item.TopLeft
            enabled: false
            picture: true
            pixels: page.pixels
            zones: page.barLayout
            menus: [qsTr("Desk"), qsTr("File"), qsTr("View")]
            firstMenu: page.values.firstMenu
            workspaces: [{ name: "1", active: true }, { name: "2", active: false }, { name: "3", active: false }]
            background: [{ number: 1, key: "sample", name: page.background[0]?.name ?? qsTr("Program"), place: "bar",
                passive: false, attention: false, sign: { drawing: "", picture: "" } }]
            cells: [
                { id: "notices", text: "", icon: "mgem-bell-unread-symbolic" },
                { id: "windows", text: "3", icon: "mgem-windows-symbolic" },
                { id: "awake", text: qsTr("Awake") },
                { id: "vpn", text: qsTr("VPN") },
                { id: "layout", text: "SE" },
                { id: "bluetooth", icon: "mgem-bluetooth-on-symbolic", text: "" },
                { id: "network", icon: "mgem-network-strong-symbolic", text: "" },
                { id: "volume", icon: "audio-volume-low", text: qsTr("%1%").arg(40) },
                { id: "battery", text: qsTr("Bat %1%").arg(85) },
                { id: "clock", text: Format.clock(now, page.values) }
            ]
            applet: Component {
                Label {
                    required property string name
                    height: implicitHeight
                    y: page.pixels.snap((sample.height - height) / 2)
                    text: name
                    font.family: Theme.barFontFamily
                    font.pixelSize: Theme.barFontSize
                    Accessible.ignored: true
                }
            }
        }

        // The frame lies over the bar, whose own edge can reach a pixel into it.
        Rectangle {
            anchors.fill: parent
            color: "transparent"
            border.width: page.pixels.line
            border.color: Theme.ink
        }
    }

    BarPlaces {
        id: boxes
        objectName: "places"
        width: page.width
        layout: page.barLayout
        nameOf: part => page.described(part)[0]
        pixels: page.pixels
        onMoved: (part, zone, before) => page.move(part, zone, before)
    }

    // Where the chosen part is, and buttons that move it.
    SettingLine {
        page: page
        label: page.described(boxes.selected)[0]
        fullName: ""

        Repeater {
            model: boxes.zones
            Button {
                required property string modelData
                objectName: "to-" + modelData
                text: modelData === "hidden" && Look.isGap(boxes.selected) ? qsTr("Delete") : boxes.titles[modelData]
                checked: boxes.zone === modelData
                pixels: page.pixels
                onClicked: if (!checked) boxes.send(modelData, page.barLayout[modelData].length)
            }
        }
        Item {
            width: 14
            height: 1
        }
        Button {
            objectName: "earlier"
            text: qsTr("Earlier")
            enabled: boxes.place > 0
            pixels: page.pixels
            onClicked: boxes.send(boxes.zone, boxes.place - 1)
        }
        Button {
            objectName: "later"
            text: qsTr("Later")
            enabled: boxes.place < page.barLayout[boxes.zone].length - 1
            pixels: page.pixels
            onClicked: boxes.send(boxes.zone, boxes.place + 1)
        }
        Button {
            objectName: "clock-settings"
            visible: boxes.selected === "clock"
            text: qsTr("Date and time...")
            pixels: page.pixels
            onClicked: page.clockRequested()
        }
    }

    SettingLine {
        page: page
        label: qsTr("Room")
        fullName: qsTr("Gaps in the menu bar")
        words: qsTr("add a gap space separator between icons")

        Button {
            objectName: "add-gap"
            text: qsTr("Add a gap")
            enabled: Look.newGap(page.values) !== ""
            pixels: page.pixels
            onClicked: page.addGap()
        }
    }

    SettingChoice {
        page: page
        setting: "firstMenu"
        label: qsTr("First menu")
        words: qsTr("logo icon stone desk word retro")
        choices: [
            { name: qsTr("Logo and Desk"), value: "both" },
            { name: qsTr("Logo"), value: "logo" },
            { name: qsTr("Desk"), value: "name" }
        ]

        Item {
            width: 14
            height: 1
        }
        Button {
            objectName: "usual"
            text: qsTr("The usual places")
            pixels: page.pixels
            onClicked: page.changed({ barParts: [], barHidden: "" })
        }
    }

    Repeater {
        // One that a choice was made for is there too when it has not been seen for long.
        model: page.background.concat(page.values.background
            .filter(one => !page.background.some(seen => seen.key === one.name)).map(one => ({ key: one.name, name: one.name })))
        SettingChoice {
            required property var modelData
            page: page
            setting: "background-" + modelData.key
            offered: !Look.hides(page.values, "background")
            label: modelData.name
            fullName: qsTr("%1 in the background").arg(modelData.name)
            words: qsTr("menu bar icon tray")
            chosen: Look.placeOf(page.values, modelData.key)
            choices: [{ name: qsTr("In the bar"), value: "bar" }, { name: qsTr("Behind the arrow"), value: "list" },
                { name: qsTr("Hidden"), value: "hidden" }]
            ask: place => page.changed({ background: Look.withPlace(page.values, modelData.key, place) })
        }
    }
}
