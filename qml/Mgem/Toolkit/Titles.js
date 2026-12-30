// SPDX-License-Identifier: GPL-3.0-or-later
// The styles for the title of the active window. This is the one description of them: TitleBand.qml draws
// from it, and so does mgem-frame, which gets it as a setting and reads it in frame/src/Titles.hpp.
//
// A style is three colours, those of the bar, of the name with the marks, and of the pattern, and after a
// colon the parts of the pattern:
//   line Y H        a line from side to side, H high and the thickness of a thin line more
//   post X Y H      an upright as wide as a thin line, repeated from side to side; with no height it is a dot
//   rise, fall      a slanted line over the whole height, repeated as well
//   across STEP N   what is repeated is N steps wide, and X counts steps
//   down STEP N     Y and H count steps, of which N fill the height
// Y, H and STEP are in units of length. A step is rounded to whole pixels, so that all distances are equal.
.pragma library

const styles = {
    lines: "paper ink ink: line 0 0, line 4 0, line 8 0, line 12 0",
    fine: "paper ink ink: down 2 6, line 0 0, line 1 0, line 2 0, line 3 0, line 4 0, line 5 0, line 6 0",
    bars: "paper ink ink: down 4 3, line 0 1, line 2 1",
    double: "paper ink ink: line 0 0, line 12 0",
    slanted: "paper ink ink: across 6 1, rise",
    crossed: "paper ink ink: across 4 2, rise, fall",
    dots: "paper ink ink: across 2 2, down 4 3, post 0 0 0, post 1 1 0, post 0 2 0, post 1 3 0",
    bricks: "paper ink ink: across 8 2, down 6 2, line 0 0, line 1 0, line 2 0, post 0 0 1, post 1 1 1",
    coloured: "paper ink frame: line 0 0, line 4 0, line 8 0, line 12 0",
    ink: "ink paper ink:",
    accent: "accent accentInk ink:",
    plain: "paper ink ink:"
};

// A bar in an accent that can hardly be told from the paper has a line above and below, or the window in use
// would look like the others.
function description(name, faint) {
    return faint && name === "accent" ? styles[name] + " line 0 0, line 12 0" : styles[name];
}

/** Returns the names of all styles. */
function names() {
    return Object.keys(styles);
}

/** Returns the names of the colours of a style: its \c back, \c front and \c pen. */
function colours(name) {
    const [back, front, pen] = styles[name].split(":")[0].split(" ");
    return { back: back, front: front, pen: pen };
}

/**
 * Returns a style as mgem-frame takes it. It knows paper and ink; the other colours are put in from
 * `colours`, which has \c accent, \c accentInk and \c frame as #rrggbb, and \c accentFaint as Look.dressed has it.
 */
function described(name, colours) {
    return description(name, colours.accentFaint).replace(/\b(accent|accentInk|frame)\b/g, word => colours[word].slice(1));
}

/**
 * Returns the pattern of a style in pixels of a screen with this `ratio`: its `height`, the `lines`
 * from side to side, each with `y` and `height`, and the `tile` that is repeated beside itself, or null.
 * A tile has a `width` and `boxes` with `x`, `y`, `width` and `height`. With `faint` the accent can hardly be told
 * from the paper.
 */
function pattern(name, ratio, faint) {
    const line = Math.max(1, Math.floor(ratio)), room = Math.round(12 * ratio);
    const parts = description(name, faint).split(":")[1].split(",").map(part => part.trim().split(" "));
    const all = word => parts.filter(part => part[0] === word).map(part => part.slice(1).map(Number));
    const [[step, steps] = [0, 0]] = all("across"), [[rise, rises] = [0, 0]] = all("down");
    // Not less than a pixel, on a screen where everything is made smaller.
    const across = step && Math.max(1, Math.round(step * ratio)), width = across * steps;
    // The steps are to fit, also where they are rounded up. What is left is shared between above and below.
    const down = rises && Math.min(Math.round(rise * ratio), Math.floor(room / rises));
    const top = rises && Math.floor((room - down * rises) / 2);
    const high = value => rises ? value * down : Math.round(value * ratio);
    const boxes = all("post").map(([x, y, height]) =>
        ({ x: x * across, y: top + high(y), width: line, height: high(height) + line }));
    // A slanted line goes one pixel to the side in each row, without grey beside it.
    for (let y = 0; y < room + line; y++) {
        if (all("fall").length)
            boxes.push({ x: y % width, y: y, width: line, height: 1 });
        if (all("rise").length)
            boxes.push({ x: (room + line - 1 - y) % width, y: y, width: line, height: 1 });
    }
    return {
        height: room + line,
        lines: all("line").map(([y, height]) => ({ y: top + high(y), height: high(height) + line })),
        tile: width ? { width: width, boxes: boxes } : null
    };
}

/**
 * Returns the tile of a pattern, as `pattern` has it, as a picture in PPM, in the colours `pen` and
 * `back`, written as #rrggbb. Qt draws an SVG in a size of its own where the scale is a fraction.
 */
function picture(pattern, pen, back) {
    const width = pattern.tile.width;
    const numbers = colour => colour.match(/[0-9a-f]{2}/gi).map(part => parseInt(part, 16)).join(" ");
    const pixels = new Array(width * pattern.height).fill(numbers(back)), ink = numbers(pen);
    for (const box of pattern.tile.boxes)
        for (let y = box.y; y < box.y + box.height; y++)
            for (let x = box.x; x < box.x + box.width; x++)
                pixels[y * width + x % width] = ink;
    return `P3 ${width} ${pattern.height} 255 ${pixels.join(" ")}\n`;
}
