// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Mgem.Toolkit

/*! A fingerprint whose lines fill in from the middle, as more of the finger is read. */
Image {
    id: picture

    /*! How much was read, from 0 to 1. */
    property real part: 0
    property real size: 96
    property real ratio: 1

    readonly property int lines: 7

    function line(index: int): string {
        const radius = 1.5 + index * 3;
        const [left, right] = [24 - radius, 24 + radius];
        const end = 44 - index * 2.2;
        const colour = index < Math.round(part * lines) ? Theme.ink : Theme.dim;
        return `<path d="M${left} ${end - (index % 2) * 3}V24A${radius} ${radius} 0 0 1 ${right} 24V${end - (index + 1) % 2 * 3}"`
            + ` stroke="${colour}" stroke-opacity="${index < Math.round(part * lines) ? 1 : 0.45}"/>`;
    }

    width: size
    height: size
    source: "data:image/svg+xml," + encodeURIComponent(
        `<svg xmlns="http://www.w3.org/2000/svg" width="${Math.round(size * ratio)}" height="${Math.round(size * ratio)}" viewBox="0 0 48 48">`
        + `<g fill="none" stroke-width="1.6" stroke-linecap="round">${[...Array(lines).keys()].map(line).join("")}</g></svg>`)
    Accessible.ignored: true
}
