// SPDX-License-Identifier: GPL-3.0-or-later
// The colours that MGEM has for what a colour tells, such as a kind of word in code or that something went wrong,
// and the 16 of a terminal, which are of them. Colours are "#rrggbb".
.pragma library
.import "Contrast.js" as Contrast

// In the order of the circle of hues, so that those beside each other are the ones closest in hue. Brown and grey
// are outside it. They are the colours of the Ao theme, with MGEM's green and cyan.
const names = ["red", "orange", "yellow", "green", "cyan", "sky", "blue", "crystal", "purple", "violet", "brown",
    "grey"];
const base = {
    dark: ["#fa7970", "#ff9000", "#ffba00", "#5fc97a", "#53c2c9", "#45b1e8", "#6eb0ff", "#99c7ff", "#d2a8ff",
        "#a870e8", "#b8946e", "#838a97"],
    light: ["#c5210f", "#a85f00", "#946c00", "#1f7a35", "#0b7285", "#0a7ab3", "#0a66c2", "#0a4fa8", "#7d2ae8",
        "#7533bd", "#906c48", "#6a7282"]
};
// A colour also has a weaker and a faint tone, with this much of it on the paper.
const tones = { "": 1, "-middle": 0.45, "-faint": 0.18 };

/** Returns the name of every colour of the palette: each of the twelve, and its "-middle" and "-faint" tone. */
function keys() {
    return names.reduce((found, name) => found.concat(Object.keys(tones).map(tone => name + tone)), []);
}

// A colour as OKLab has it, in which a step looks about as large everywhere: lightness, green to red, blue to yellow.
function lab(colour) {
    const [r, g, b] = [1, 3, 5].map(at => parseInt(colour.slice(at, at + 2), 16) / 255)
        .map(value => value <= 0.04045 ? value / 12.92 : Math.pow((value + 0.055) / 1.055, 2.4));
    const l = Math.cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b);
    const m = Math.cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b);
    const s = Math.cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b);
    return [0.2104542553 * l + 0.793617785 * m - 0.0040720468 * s,
        1.9779984951 * l - 2.428592205 * m + 0.4505937099 * s,
        0.0259040371 * l + 0.7827717662 * m - 0.808675766 * s];
}

/** Returns a colour as OKLCH has it: its lightness from 0 to 1, its strength, and its hue in degrees, 0 for a grey. */
function lch(colour) {
    const [light, a, b] = lab(colour), strength = Math.hypot(a, b);
    return [light, strength, strength < 0.0005 ? 0 : (Math.atan2(b, a) * 180 / Math.PI + 360) % 360];
}

/** Returns the name of the colour that looks most like one, of `colours`, an object with colours by their names. */
function nearest(colour, colours) {
    const wanted = lab(colour);
    const far = name => Math.hypot(...lab(colours[name]).map((value, i) => value - wanted[i]));
    return Object.keys(colours).map(name => [far(name), name]).sort((one, other) => one[0] - other[0])[0]?.[1] ?? "";
}

// The colour of a lightness, a strength and a hue. One that no screen has is weakened until it has it.
function fromLch(light, chroma, hue) {
    for (;; chroma *= 0.97) {
        const a = chroma * Math.cos(hue), b = chroma * Math.sin(hue);
        const l = Math.pow(light + 0.3963377774 * a + 0.2158037573 * b, 3);
        const m = Math.pow(light - 0.1055613458 * a - 0.0638541728 * b, 3);
        const s = Math.pow(light - 0.0894841775 * a - 1.291485548 * b, 3);
        const linear = [4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s,
            -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s,
            -0.0041960863 * l - 0.7034186147 * m + 1.707614701 * s];
        if (chroma < 0.002 || linear.every(value => value >= -0.002 && value <= 1.002))
            return "#" + linear.map(value => Math.min(1, Math.max(0, value)))
                .map(value => value <= 0.0031308 ? 12.92 * value : 1.055 * Math.pow(value, 1 / 2.4) - 0.055)
                .map(value => Math.round(value * 255).toString(16).padStart(2, "0")).join("");
    }
}

// Returns a colour as a theme turns it: `strength` times as strong, and its hue pulled the part `pull` of the way
// to the hue `towards`, in degrees, though never far.
function turned(colour, turn) {
    if (!turn || turn.strength === 1 && turn.pull === 0)
        return colour;
    const [light, a, b] = lab(colour), full = 2 * Math.PI;
    let hue = Math.atan2(b, a);
    const way = ((turn.towards * Math.PI / 180 - hue + Math.PI) % full + full) % full - Math.PI;
    hue += Math.max(-0.2, Math.min(0.2, way * turn.pull * 0.5));
    return fromLch(light, Math.hypot(a, b) * turn.strength, hue);
}

/**
 * Returns the palette of a theme, by the names that keys() has. `colours` are its own, as Look.theme has them. A
 * colour that the theme gives is taken as it is. The others are the usual ones turned as the theme's `turn` says,
 * and moved towards the ink until they can be read on the paper.
 */
function palette(colours) {
    const found = {}, usual = base[Contrast.isDark(colours) ? "dark" : "light"];
    names.forEach((name, i) => {
        const full = colours[name] || Contrast.readable(turned(usual[i], colours.turn), colours, 4.5);
        for (const [tone, share] of Object.entries(tones))
            found[name + tone] = colours[name + tone] || Contrast.mix(colours.paper, full, share);
    });
    return found;
}

/**
 * Returns the 16 colours of a terminal: black, red, green, yellow, blue, magenta,
 * cyan and white, then their bright forms. Blue is the palette's sky and cyan its crystal, and a bright hue is as
 * the plain one, as the MGEM themes for Tuatara have them. Programs use black and white for text as well as for
 * backgrounds, so both can be told from the paper, and each can be read on the other.
 */
function terminal(colours) {
    const dark = Contrast.isDark(colours), found = palette(colours), { paper, ink } = colours;
    const hues = ["red", "green", "yellow", "sky", "purple", "crystal"].map(name => found[name]);
    const grey = Contrast.mix(paper, ink, 0.55);
    const [black, white, brightBlack, brightWhite] = dark
        ? [Contrast.mix(paper, ink, 0.25), ink, found.grey, Contrast.mix(ink, "#ffffff", 0.7)]
        : [ink, grey, Contrast.mix(paper, ink, 0.63), grey];
    return [black, ...hues, white, brightBlack, ...hues, brightWhite]
        .map((colour, i) => i === 0 && dark ? colour : Contrast.readable(colour, colours, 4.5));
}
