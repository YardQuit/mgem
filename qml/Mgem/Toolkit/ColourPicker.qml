// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick

/*!
    Chooses a colour by its hue, its saturation and its brightness, or by its code. Each change
    is told of at once: bind \l colour to what is changed.
*/
Item {
    id: picker

    /*! The colour, as "#rrggbb". */
    property string colour: "#000000"
    property PixelGrid pixels: PixelGrid {}

    /*! Another colour was asked for, as "#rrggbb". */
    signal chosen(colour: string)
    /*! The person is done with it. */
    signal finished

    // Kept beside the colour: grey has no hue, and black no saturation, that could be read back.
    property int hue: 0
    property int saturation: 0
    property int brightness: 0
    property string told: ""

    readonly property real labelWidth: pixels.snap(Theme.fontSize * 10)
    readonly property real amountWidth: pixels.snap(Theme.fontSize * 4.5)

    /*! Takes the keyboard. */
    function takeFocus() {
        hues.slider.forceActiveFocus();
    }

    function read() {
        if (colour === told)
            return;
        told = colour;
        const found = Qt.color(colour);
        if (found.hsvHue >= 0)
            hue = Math.round(found.hsvHue * 360) % 360;
        saturation = Math.round(found.hsvSaturation * 100);
        brightness = Math.round(found.hsvValue * 100);
        code.text = colour;
    }

    function mix() {
        told = Qt.hsva(hue / 360, saturation / 100, brightness / 100, 1).toString();
        code.text = told;
        chosen(told);
    }

    // What is typed is taken as it is, and not by way of the sliders, which are coarser.
    function type(text: string) {
        const found = /^\s*#?([0-9a-f]{6})\s*$/i.exec(text);
        if (!found)
            return;
        const typed = "#" + found[1].toLowerCase();
        if (typed !== told)
            chosen(typed);
    }

    implicitHeight: lines.y + lines.height + 18
    onColourChanged: read()
    Component.onCompleted: read()

    component Line: Row {
        id: line
        property string label
        property string amount
        property alias value: slider.value
        property alias to: slider.to
        property alias gradient: slider.gradient
        property alias slider: slider
        signal moved(value: int)

        width: lines.width
        height: picker.pixels.snap(Theme.fontSize + 14)

        Label {
            width: picker.labelWidth
            height: parent.height
            verticalAlignment: Text.AlignVCenter
            text: line.label
            elide: Text.ElideRight
        }
        Slider {
            id: slider
            width: parent.width - picker.labelWidth - picker.amountWidth
            height: parent.height
            label: line.label
            pixels: picker.pixels
            onMoved: value => line.moved(value)
        }
        Label {
            width: picker.amountWidth
            height: parent.height
            horizontalAlignment: Text.AlignRight
            verticalAlignment: Text.AlignVCenter
            text: line.amount
        }
    }

    Column {
        id: lines
        x: 18
        y: 18
        width: parent.width - 36
        spacing: 12

        Rectangle {
            objectName: "sample"
            width: parent.width
            height: picker.pixels.snap(Theme.fontSize * 6)
            radius: 7
            color: picker.colour
            border.width: picker.pixels.line
            border.color: Theme.ink
        }

        Line {
            id: hues
            label: qsTr("Hue")
            amount: picker.hue + "\u00b0"
            value: picker.hue
            to: 359
            slider.objectName: "hue"
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: "#ff0000" }
                GradientStop { position: 1 / 6; color: "#ffff00" }
                GradientStop { position: 2 / 6; color: "#00ff00" }
                GradientStop { position: 3 / 6; color: "#00ffff" }
                GradientStop { position: 4 / 6; color: "#0000ff" }
                GradientStop { position: 5 / 6; color: "#ff00ff" }
                GradientStop { position: 1; color: "#ff0000" }
            }
            onMoved: value => { picker.hue = value; picker.mix(); }
        }
        Line {
            label: qsTr("Saturation")
            amount: picker.saturation + " %"
            value: picker.saturation
            slider.objectName: "saturation"
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: Qt.hsva(0, 0, picker.brightness / 100, 1) }
                GradientStop { position: 1; color: Qt.hsva(picker.hue / 360, 1, picker.brightness / 100, 1) }
            }
            onMoved: value => { picker.saturation = value; picker.mix(); }
        }
        Line {
            label: qsTr("Brightness")
            amount: picker.brightness + " %"
            value: picker.brightness
            slider.objectName: "brightness"
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: "#000000" }
                GradientStop { position: 1; color: Qt.hsva(picker.hue / 360, picker.saturation / 100, 1, 1) }
            }
            onMoved: value => { picker.brightness = value; picker.mix(); }
        }

        Row {
            width: parent.width
            Label {
                width: picker.labelWidth
                height: code.height
                verticalAlignment: Text.AlignVCenter
                text: qsTr("Code")
            }
            TextBox {
                id: code
                objectName: "code"
                width: picker.pixels.snap(Theme.fontSize * 9)
                label: qsTr("Code")
                pixels: picker.pixels
                onEdited: picker.type(text)
                // One that is no colour gives way to the one in use.
                onAccepted: text = picker.colour
            }
        }

        Item {
            width: parent.width
            height: ok.height + 4
            Button {
                id: ok
                objectName: "done"
                x: parent.width - width - 3
                y: 4
                width: implicitWidth + 16
                text: qsTr("OK")
                primary: true
                pixels: picker.pixels
                onClicked: picker.finished()
            }
        }
    }
}
