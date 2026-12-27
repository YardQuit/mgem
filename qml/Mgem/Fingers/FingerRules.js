// SPDX-License-Identifier: GPL-3.0-or-later
// What the programs of fprintd say, and what is made of it.
.pragma library

/*! The fingers as fprintd calls them, the left hand's little finger first. */
const all = ["left-little-finger", "left-ring-finger", "left-middle-finger", "left-index-finger", "left-thumb",
    "right-thumb", "right-index-finger", "right-middle-finger", "right-ring-finger", "right-little-finger"];

/*!
    What fprintd-list says: the \c device in use, or empty without a reader, and the \c stored
    fingers.
*/
function report(text) {
    const device = /^Using device (\/net\/reactivated\/Fprint\/Device\/\d+)$/m.exec(text)?.[1] ?? "";
    const named = text.split("\n").map(line => /^ - #\d+: ([a-z-]+)$/.exec(line)?.[1]);
    return { device: device, stored: device === "" ? [] : all.filter(finger => named.includes(finger)) };
}

/*! The result in a line of fprintd-enroll, such as "enroll-stage-passed", or empty. */
function result(line) {
    return /^Enroll result: (enroll-[a-z-]+)$/.exec(line)?.[1] ?? "";
}
