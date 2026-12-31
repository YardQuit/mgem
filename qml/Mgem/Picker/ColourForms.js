// SPDX-License-Identifier: GPL-3.0-or-later
// The ways to write a colour. Colours are kept as "#rrggbb", and every other form is worked out from that.
.pragma library
.import "../Toolkit/Palette.js" as Palette

const parts = colour => [1, 3, 5].map(at => parseInt(colour.slice(at, at + 2), 16));

// The hue in degrees, and what HSL and HSV are made of: the largest part and the smallest, from 0 to 1.
function wheel(colour) {
    const [red, green, blue] = parts(colour).map(value => value / 255);
    const most = Math.max(red, green, blue), least = Math.min(red, green, blue), between = most - least;
    const sixth = between === 0 ? 0 : most === red ? (green - blue) / between
        : most === green ? (blue - red) / between + 2
        : (red - green) / between + 4;
    return [(sixth * 60 + 360) % 360, most, least];
}

const percent = value => Math.round(value * 100) + "%";
const degrees = value => Math.round(value) % 360;

function hsl(colour) {
    const [hue, most, least] = wheel(colour), light = (most + least) / 2;
    const strong = most === least ? 0 : (most - least) / (1 - Math.abs(2 * light - 1));
    return `hsl(${degrees(hue)} ${percent(strong)} ${percent(light)})`;
}

function hsv(colour) {
    const [hue, most, least] = wheel(colour);
    return `hsv(${degrees(hue)} ${percent(most === 0 ? 0 : (most - least) / most)} ${percent(most)})`;
}

function oklch(colour) {
    const [light, strength, hue] = Palette.lch(colour);
    return `oklch(${(light * 100).toFixed(1)}% ${strength.toFixed(3)} ${(Math.round(hue * 10) / 10 % 360).toFixed(1)})`;
}

const writers = {
    hex: colour => colour,
    rgb: colour => `rgb(${parts(colour).join(", ")})`,
    hsl: hsl,
    hsv: hsv,
    oklch: oklch,
    unit: colour => parts(colour).map(value => (value / 255).toFixed(3)).join(", ")
};

/** The names of the forms, in the order in which they are shown. */
const forms = Object.keys(writers);

/** Returns the colour that a text stands for, as "#rrggbb", or an empty text. It can be hex or rgb(). */
function read(text) {
    const hex = /^\s*#?([0-9a-f]{6}|[0-9a-f]{3})\s*$/i.exec(text)?.[1].toLowerCase();
    if (hex)
        return "#" + (hex.length === 6 ? hex : Array.from(hex, one => one + one).join(""));
    const found = /^\s*rgb\(\s*(\d{1,3})\s*[ ,]\s*(\d{1,3})\s*[ ,]\s*(\d{1,3})\s*\)\s*$/i.exec(text)?.slice(1)
        .map(Number);
    return found?.every(value => value < 256)
        ? "#" + found.map(value => value.toString(16).padStart(2, "0")).join("") : "";
}

/** Returns a colour as text in one of the forms. */
function written(colour, form) {
    return (writers[form] ?? writers.hex)(colour);
}
