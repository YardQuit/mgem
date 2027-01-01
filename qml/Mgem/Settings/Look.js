// SPDX-License-Identifier: GPL-3.0-or-later
// Reads the settings file and theme files, both JSON, and checks what they say.
// A theme may come from anyone, and other programs' settings are made from it, so
// nothing passes on unchecked.
.pragma library
.import Mgem.Toolkit as Toolkit
.import "Depth.js" as Depth
.import "ProgramGroups.js" as ProgramGroups
.import "StripLayouts.js" as StripLayouts
.import "WindowSizes.js" as WindowSizes

const colour = /^#[0-9a-fA-F]{6}$/;
const frameColour = /^(theme|ink|#[0-9a-fA-F]{6})$/;
const otherFrames = /^(theme|ink|none|#[0-9a-fA-F]{6})$/;
const themeOrOwn = /^(theme|#[0-9a-fA-F]{6})$/;
// A part of the menu bar: MGEM's by a word, an applet by "applet:" and the name of its folder.
const barPart = /^([a-z]+|applet:[A-Za-z0-9._-]+)$/;
// Several of them with commas between.
const barNames = /^(([a-z]+|applet:[A-Za-z0-9._-]+)(,(?=.)|$))*$/;
// Where a part is: in a zone of the bar, or not shown.
const barZones = ["left", "centre", "right", "hidden"];
// The gaps that there can be among the parts of the menu bar. Their names are letters only, which older versions read,
// pass over and keep in their places.
const barGaps = Array.from("abcdefghijklmnop", letter => "gap" + letter);
const themeId = /^[a-z0-9][a-z0-9_-]{0,63}$/;
const path = /^(\/[^\x00-\x1f\x7f]{1,4000})?$/;
const layouts = /^([A-Za-z0-9_-]+(\([A-Za-z0-9_-]+\))?(,(?=.)|$)){0,4}$/;
const plain = /^[^\x00-\x1f\x7f"\\]{1,100}$/;
const titleStyle = new RegExp(`^(${Toolkit.Titles.names().join("|")})$`);
// The name of a font, or empty for the one that would be used anyway.
const ownFont = /^[^\x00-\x1f\x7f"\\]{0,100}$/;
// The size of such a font, where 0 stands for the same.
const ownSize = { value: 0, from: 10, to: 20, off: true };

// Hyprland's name of a pointing device. It comes from the hardware, and what uses it must take any character.
const deviceName = /^[^\0]{1,200}$/;

// What a choice for a program is kept under: its id, or its name.
const programKey = /^[^\x00-\x1f\x7f]{1,100}$/;


// A collection of programs, and the category a program was put in by hand. ProgramGroups knows which there are.
const collectionRules = {
    name: { value: "", made: ProgramGroups.cut },
    programs: { value: [], made: ProgramGroups.ids }
};
const movedRules = {
    name: { value: "", form: { test: ProgramGroups.readable } },
    category: { value: "", form: /^[a-z]{1,20}$/ }
};

// The settings that a pointing device can have of its own.
const pointerRules = {
    name: { value: "", form: deviceName },
    pointerSpeed: { value: 0, from: -10, to: 10 },
    pointerAcceleration: { value: true },
    leftHanded: { value: false },
    natural: { value: false }
};

// How many windows stand side by side in Strip, on all screens and on one with a number of its own.
const stripWindows = { value: 2, from: 1, to: 6 };
// A screen is known by the name that screens.json has it by.
const screenRules = {
    name: { value: "", form: /^[A-Za-z0-9_.-]{1,64}$/ },
    windows: stripWindows
};
// Widths that do not fill the screen are made to, by their proportions.
const layoutRules = {
    name: { value: "", form: { test: StripLayouts.isName } },
    widths: { value: StripLayouts.equal(2), made: StripLayouts.checked },
    // Each is left out where there is none. Those after the first count what was read before them.
    programs: { value: undefined, made: StripLayouts.checkedPrograms },
    below: { value: undefined, made: StripLayouts.checkedBelow },
    stacks: { value: undefined, made: StripLayouts.checkedStacks }
};
// A workspace is known by its number, which is its name in Hyprland.
const useRules = {
    name: { value: "", form: /^[1-9]$/ },
    layout: { value: "", form: { test: StripLayouts.isName } }
};

const settingRules = {
    theme: { value: "green", form: themeId },
    dark: { value: false },
    deskColour: { value: "theme", form: themeOrOwn },
    accentColour: { value: "theme", form: themeOrOwn },
    font: { value: "Cascadia Mono NF", form: plain },
    fontSize: { value: 14, from: 10, to: 20 },
    // The menu bar, terminals and programs that want a fixed width go by the two above unless these say otherwise.
    barFont: { value: "", form: ownFont },
    barFontSize: ownSize,
    terminalFont: { value: "", form: ownFont },
    terminalFontSize: ownSize,
    fixedFont: { value: "", form: ownFont },
    fixedFontSize: ownSize,
    // Without a font here, programs keep the one for documents that they had before MGEM, and its size.
    documentFont: { value: "", form: ownFont },
    documentFontSize: ownSize,
    // What stands for the first menu of the bar: MGEM's logo, its name, Desk, or both. Older settings have only whether
    // it is the name.
    firstMenu: {
        value: "logo", form: /^(logo|name|both)$/,
        older: found => found?.deskWord === true ? "name" : undefined
    },
    // Where the parts of the menu bar are. Those of one zone stand in the order they have here. A part that is not
    // named is at the right, such as an applet that is new. A gap is empty room, and is there only where it is named.
    barParts: {
        value: [], most: 64,
        each: { name: { value: "", form: barPart }, zone: { value: "right", form: /^(left|centre|right|hidden)$/ } }
    },
    // What older settings leave out of the bar. barParts goes before it, part by part.
    barHidden: { value: "", form: barNames },
    // Where the icons of programs in the background are, for those that are not in the menu bar: in the list behind
    // its arrow, or nowhere.
    background: {
        value: [], most: 64,
        each: { name: { value: "", form: programKey }, place: { value: "bar", form: /^(bar|list|hidden)$/ } }
    },
    // Whether only critical notices of programs come on the screen.
    notDisturbed: { value: false },
    // What becomes of the notices of a program that are not shown as they come: only kept, or not even that.
    notices: {
        value: [], most: 64,
        each: { name: { value: "", form: programKey }, show: { value: "yes", form: /^(yes|keep|never)$/ } }
    },
    corners: { value: 9, from: 0, to: 20 },
    // Shadows, dimming and the gap around windows, where they are not as usual.
    depth: { value: [], each: Depth.entryRules, most: 8, olderRules: Depth.olderRules, older: Depth.older },
    iconSize: { value: 48, from: 32, to: 96 },
    sheets: { value: 2, from: 1, to: 3 },
    gap: { value: 10, from: 0, to: 32 },
    stripTitles: { value: true },
    gridTitles: { value: true },
    stripWindows: stripWindows,
    // The screens whose number is not the one above, by name.
    stripScreens: { value: [], each: screenRules, most: 16 },
    // The saved layouts, and the workspaces that use one in place of that number.
    stripLayouts: { value: [], each: layoutRules, most: StripLayouts.most },
    stripUses: { value: [], each: useRules, most: 9 },
    // The sizes of one's own for a window, such as "1000x700", and whether the last one was measured with the frame.
    windowSizes: { value: [], each: { name: { value: "", form: { test: WindowSizes.isSize } } }, most: WindowSizes.most },
    sizeFramed: { value: false },
    // The title of the active window: in Desktop, also of dialogs and accessories, and in Strip and Grid.
    titleStyle: { value: "lines", form: titleStyle },
    tiledTitleStyle: { value: "ink", form: titleStyle },
    activeFrame: { value: true },
    frameColour: { value: "theme", form: frameColour },
    otherFrames: { value: "theme", form: otherFrames },
    // Whether a stack is still one with a single window left, and its workspace remembers it when that closes.
    stacksStay: { value: false },
    // The title of a stack: the part of the window in front, and those of the others.
    stackActive: { value: "theme", form: frameColour },
    stackOther: { value: "theme", form: frameColour },
    frameWidth: { value: 3, from: 1, to: 8 },
    wallpaper: { value: "", form: path },
    wallpaperToned: { value: false },
    // Whether MGEM's login screen has the person's colours when the person is chosen there.
    loginColours: { value: true },
    // The window with the programs: whether its list is shown, the collections, and the programs that were put in
    // another category than their own.
    programList: { value: false },
    // Lists of what a person made are \c whole: one that cannot all be read is not written over.
    collections: { value: [], each: collectionRules, most: ProgramGroups.most, whole: true },
    programCategories: { value: [], each: movedRules, most: ProgramGroups.mostMoved, whole: true },
    fileView: { value: "icons", form: /^(icons|list|details)$/ },
    fileOrder: { value: "name", form: /^(name|date|size|type)$/ },
    oneClick: { value: false },
    // Pictures of the screen: whether the pointer is in them, whether a window has its frame, and after how many seconds.
    screenshotPointer: { value: false },
    screenshotFrame: { value: true },
    screenshotDelay: { value: 0, from: 0, to: 60 },
    // Whether the pointer is in recordings, which mostly show how something is done.
    recordPointer: { value: true },
    // How a colour is written that is copied, as Picker/ColourForms.js has it.
    pickerForm: { value: "hex", form: /^(hex|rgb|hsl|hsv|oklch|unit)$/ },
    textWrap: { value: true },
    textNumbers: { value: true },
    clickFocus: { value: true },
    browserTitle: { value: true },
    browserColours: { value: true },
    // Whether programs that draw a title bar themselves have a close button in it.
    ownClose: { value: true },
    // By how many percent a step of the wheel over the menu bar changes the volume.
    volumeStep: { value: 2, from: 1, to: 10 },
    pointerSpeed: pointerRules.pointerSpeed,
    pointerAcceleration: pointerRules.pointerAcceleration,
    leftHanded: pointerRules.leftHanded,
    // The pointing devices that do not follow the settings for all, by name.
    pointers: { value: [], each: pointerRules, most: 64 },
    hidePointer: { value: 0, from: 0, to: 30 },
    hidePointerTyping: { value: false },
    mouseNatural: { value: false },
    padNatural: { value: true },
    padTap: { value: true },
    padDrag: { value: true },
    padDragLock: { value: false },
    padOffTyping: { value: true },
    repeatDelay: { value: 600, from: 150, to: 1000 },
    repeatRate: { value: 25, from: 10, to: 60 },
    layouts: { value: "", form: layouts },
    layoutSwitch: { value: "", form: /^(|grp:(alt_shift|ctrl_shift|caps)_toggle)$/ },
    capsLock: { value: "", form: /^(|none|ctrl:nocaps|caps:escape)$/ },
    composeKey: { value: "", form: /^(|none|compose:(ralt|menu))$/ },
    // In minutes, 0 for never.
    mainsDim: { value: 10, from: 0, to: 60 },
    mainsOff: { value: 15, from: 0, to: 60 },
    mainsSleep: { value: 0, from: 0, to: 120 },
    batteryDim: { value: 3, from: 0, to: 60 },
    batteryOff: { value: 5, from: 0, to: 60 },
    batterySleep: { value: 15, from: 0, to: 120 },
    powerKey: { value: "", form: /^(|sleep|none)$/ },
    // In minutes, on mains and on battery alike.
    lockAfter: { value: 15, from: 0, to: 120 },
    sleepLocks: { value: true },
    fingerUnlock: { value: true },
    lid: { value: "", form: /^(|none)$/ },
    // Whether the session tells of one's own keys that end soon.
    keyReminder: { value: true },
    // The server that is asked for the keys of others.
    keyServer: { value: "hkps://keys.openpgp.org", form: /^hkps?:\/\/[a-z0-9.-]{1,200}(:[0-9]{1,5})?$/ },
    // The locale that dates, numbers and money are written by, or empty for that of the session.
    region: { value: "", form: /^(|[a-z]{2,3}_[A-Z]{2})$/ },
    clockHours: { value: "", form: /^(|12|24)$/ },
    clockSeconds: { value: false },
    clockDate: { value: true },
    // Without the date the time is shown, whatever this says.
    clockTime: { value: true },
    clockWeek: { value: false },
    weekStart: { value: "", form: /^(|monday|saturday|sunday)$/ },
    // The prompt of Bash, which mgem-prompt draws. It reads these itself, by the same usual values and limits.
    prompt: { value: true },
    promptSudo: { value: true },
    promptRemote: { value: true },
    promptContainer: { value: true },
    promptGit: { value: true },
    promptCounts: { value: true },
    promptTime: { value: true },
    promptFolders: { value: 3, from: 1, to: 5 },
    promptLines: { value: 2, from: 1, to: 2 },
    // Whether MGEM's terminal says in its title that ssh is in front.
    terminalRemote: { value: true }
};

// How a theme turns the usual palette its way: how strong its colours are, and how far their hues are pulled
// towards one of its own, in degrees.
const turnRules = {
    strength: { value: 1, from: 0, to: 1.5, fraction: true },
    pull: { value: 0, from: 0, to: 1, fraction: true },
    towards: { value: 0, from: 0, to: 360, fraction: true }
};

// The colours of a theme by day and by night.
const colourRules = {
    light: {
        paper: { value: "#fafafa", form: colour },
        ink: { value: "#000000", form: colour },
        desk: { value: "#4fc36b", form: colour },
        accent: { value: "#35a152", form: colour },
        accentInk: { value: "#000000", form: colour },
        dim: { value: "#737373", form: colour },
        frame: { value: "#ff5a1f", form: colour }
    },
    dark: {
        paper: { value: "#080d15", form: colour },
        ink: { value: "#dadada", form: colour },
        desk: { value: "#1f4a2c", form: colour },
        accent: { value: "#3fa662", form: colour },
        accentInk: { value: "#0b0d10", form: colour },
        dim: { value: "#8a948c", form: colour },
        frame: { value: "#ff7a45", form: colour }
    }
};

// A theme can give any colour of the palette in place of the one that would be worked out. Empty says it does not.
for (const rules of [colourRules.light, colourRules.dark])
    for (const name of Toolkit.Palette.keys())
        rules[name] = { value: "", form: colour };

// Returns the JSON object in `text`, or null.
function objectIn(text) {
    try {
        const found = JSON.parse(text);
        return found && typeof found === "object" && !Array.isArray(found) ? found : null;
    } catch (error) {
        return null;
    }
}

function fits(rule, given) {
    if (rule.form)
        return typeof given === "string" && rule.form.test(given);
    return typeof given === typeof rule.value;
}

// Returns the entries of a list, each checked as `rule` says. One without a name of its own is left out, and
// so are those after the most that there can be.
function checkEach(key, given, rule) {
    const values = [], problems = [], names = new Set([""]), entries = Array.isArray(given) ? given : [given];
    if (entries.length > rule.most)
        problems.push(`"${key}" has more than ${rule.most} entries, and the rest are left out`);
    for (const entry of entries.slice(0, rule.most)) {
        const found = check(entry, rule.each);
        if (names.has(found.values.name)) {
            problems.push(`"${key}" has an entry without a name of its own, which is left out`);
            continue;
        }
        names.add(found.values.name);
        values.push(found.values);
        problems.push(...found.problems.map(problem => `In "${key}", ${problem}`));
    }
    return { values: values, problems: problems };
}

function wrong(key, given, value) {
    const now = value === undefined ? "left out" : JSON.stringify(value);
    return `"${key}" cannot be ${JSON.stringify(given)}, so it is ${now}`;
}

function check(found, rules) {
    const values = {}, problems = [], mistaken = [];
    const tell = (key, more) => {
        problems.push(...more);
        if (more.length)
            mistaken.push(key);
    };
    for (const key of Object.keys(rules)) {
        const rule = rules[key];
        let given = found?.[key];
        if (given === undefined && rule.olderRules) {
            // What is wrong in the older ones is told by their own names.
            const old = check(found, rule.olderRules);
            tell(key, old.problems);
            given = rule.older(old.values);
        } else if (given === undefined) {
            given = rule.older?.(found);
        }
        if (rule.value !== undefined)
            values[key] = rule.value;
        if (given === undefined)
            continue;
        if (rule.each) {
            const list = checkEach(key, given, rule);
            values[key] = list.values;
            tell(key, list.problems);
            continue;
        }
        if (rule.made) {
            const made = rule.made(given, values) ?? rule.value;
            if (made !== undefined)
                values[key] = made;
            if (JSON.stringify(made) !== JSON.stringify(given))
                tell(key, [wrong(key, given, values[key])]);
            continue;
        }
        const limited = "from" in rule && !(rule.off && given === 0);
        if (fits(rule, given))
            values[key] = limited ? Math.max(rule.from, Math.min(rule.to, given)) : given;
        if (limited && !rule.fraction)
            values[key] = Math.round(values[key]);
        if (values[key] !== given)
            tell(key, [wrong(key, given, values[key])]);
    }
    return { values: values, problems: problems, mistaken: mistaken, broken: !found };
}

/**
 * Returns the settings in the text of a settings file: `values`, with the usual
 * value for what is missing or wrong, `problems`, a sentence for each wrong one,
 * `mistaken`, the names of those, and `broken`, whether the text is no JSON object at all.
 */
function settings(text) {
    return check(objectIn(text), settingRules);
}

/** The text of a theme file whose colours are all the usual ones. */
const usualTheme = '{ "light": {}, "dark": {} }';

/** Returns the text of a settings file that has only light or dark mode from another `text`, whatever is in that. */
function modeOnly(text) {
    return JSON.stringify({ dark: settings(text).values.dark });
}

/**
 * Returns the name and colours in the text of a theme file, in the same form as
 * `settings`. A theme has colours for `light`, for `dark` or for both; one that has
 * not what is asked for with `dark` gives what it has. The ink can always be read on
 * the paper. `turn` says how it turns the palette, and each colour of the palette is
 * empty unless the theme gives it.
 */
function theme(text, dark) {
    const found = objectIn(text), wanted = dark ? "dark" : "light", other = dark ? "light" : "dark";
    const isSet = name => typeof found?.[name] === "object" && found[name] !== null;
    const mode = !isSet(wanted) && isSet(other) ? other : wanted;
    const colours = check(isSet(mode) ? found[mode] : null, colourRules[mode]);
    const title = check(found, { name: { value: "Theme", form: plain } });
    const turn = check(found?.turn, turnRules);
    // With ink like paper nothing could be read, nor another theme be chosen.
    const { paper, ink } = colours.values;
    if (Toolkit.Contrast.contrast(paper, ink) < 3) {
        colours.values.ink = Toolkit.Contrast.readableOn(paper, { paper: "#ffffff", ink: "#000000" });
        colours.problems.push(`"ink" cannot be read on "paper", so it is "${colours.values.ink}"`);
    }
    return {
        values: Object.assign(title.values, colours.values, { turn: turn.values }),
        problems: title.problems.concat(colours.problems, turn.problems.map(problem => `In "turn", ${problem}`)),
        broken: colours.broken
    };
}

/**
 * Returns the colour that `choice` stands for in a theme, as a value of `setting`: deskColour, accentColour,
 * frameColour, otherFrames, stackActive or stackOther. For "none" it is one that lets everything through.
 */
function colourOf(setting, choice, colours) {
    const usual = { deskColour: "desk", accentColour: "accent", frameColour: "frame", otherFrames: "dim", stackActive: "paper", stackOther: "paper" }[setting];
    return { theme: colours[usual], ink: colours.ink, none: "#00000000" }[choice] ?? choice;
}

/**
 * Returns a theme's colours, as `theme` has them, with what the settings put in their place. On an accent of one's
 * own, names and marks are in the ink or the paper. `accentFaint` says that the accent can hardly be told from the
 * paper, so that what it fills needs a line of its own.
 */
function dressed(colours, values) {
    const found = Object.assign({}, colours);
    if (values.deskColour !== "theme")
        found.desk = values.deskColour;
    if (values.accentColour !== "theme") {
        found.accent = values.accentColour;
        found.accentInk = Toolkit.Contrast.readableOn(found.accent, found);
    }
    found.accentFaint = Toolkit.Contrast.faint(found.accent, found.paper);
    return found;
}

/** Returns the limits, `from` and `to`, of a setting that is a number. With `off` it can be 0 as well. */
function limits(name) {
    return settingRules[name];
}

/** Whether a theme's file may have this name, without its ending. A path may not. */
function isThemeId(id) {
    return themeId.test(id);
}

/** Returns where a part of the menu bar is: "left", "centre", "right", or "hidden" for not shown. */
function zoneOf(values, part) {
    return values.barParts.find(one => one.name === part)?.zone
        ?? (values.barHidden.split(",").includes(part) ? "hidden" : "right");
}

/** Whether a part of the menu bar is left out. */
function hides(values, part) {
    return zoneOf(values, part) === "hidden";
}

/** Whether a part of the menu bar is a gap, which is empty room. */
function isGap(part) {
    return barGaps.includes(part);
}

// All parts but the gaps that there can be, with the applets of these folders, in the order they have when nothing is
// said.
function usualParts(applets) {
    return ["background", "notices", "windows", "workspaces", ...applets.map(name => "applet:" + name), "awake", "vpn", "layout",
        "volume", "battery", "clock"];
}

/**
 * Returns what is in each zone of the menu bar, `left`, `centre` and `right`, and what is not shown, `hidden`: lists
 * of parts in their order. `applets` are the names of the folders of those that are installed. A part that the settings
 * say nothing about comes to the right, before the first there that it usually stands before.
 */
function barLayout(values, applets) {
    const parts = usualParts(applets), layout = { left: [], centre: [], right: [], hidden: [] };
    for (const one of values.barParts)
        if (parts.includes(one.name) || isGap(one.name) && one.zone !== "hidden")
            layout[one.zone].push(one.name);
    parts.forEach((part, place) => {
        if (values.barParts.some(one => one.name === part))
            return;
        const zone = layout[zoneOf(values, part)];
        const next = zone.findIndex(other => parts.indexOf(other) > place);
        zone.splice(next < 0 ? zone.length : next, 0, part);
    });
    return layout;
}

/**
 * Returns `barParts` of the settings with `part` in `zone`, before the part `before`, or at the end of the zone when
 * that is empty. What is named there and not installed now keeps its place. A gap that is to be "hidden" is taken out.
 */
function withZone(values, applets, part, zone, before) {
    const list = values.barParts.slice(), layout = barLayout(values, applets);
    for (const name of barZones) {
        layout[name].forEach((other, place) => {
            if (list.some(one => one.name === other))
                return;
            // After the one that it follows in the bar.
            const at = place > 0 ? list.findIndex(one => one.name === layout[name][place - 1]) + 1
                : list.findIndex(one => one.zone === name);
            list.splice(at < 0 ? list.length : at, 0, { name: other, zone: name });
        });
    }
    const others = list.filter(one => one.name !== part);
    const at = others.findIndex(one => one.name === before && one.zone === zone);
    if (!(isGap(part) && zone === "hidden"))
        others.splice(at < 0 ? others.length : at, 0, { name: part, zone: zone });
    return others.slice(0, settingRules.barParts.most);
}

/** Returns the name that a new gap would have, or empty when there are as many as there can be. */
function newGap(values) {
    return barGaps.find(name => !values.barParts.some(one => one.name === name && one.zone !== "hidden")) ?? "";
}

/** Returns where the icon of a background program is: "bar", "list" for behind the arrow, or "hidden". */
function placeOf(values, program) {
    return values.background.find(one => one.name === program)?.place ?? "bar";
}

/** Returns `background` of the settings with another place for a program. */
function withPlace(values, program, place) {
    return withChoice(values, "background", program, { place: place });
}

/** Returns what becomes of the notices of a program: "yes" for shown, "keep" for only kept, or "never". */
function noticesOf(values, program) {
    return values.notices.find(one => one.name === program)?.show ?? "yes";
}

/** Returns `notices` of the settings with another choice for a program. */
function withNotices(values, program, show) {
    return withChoice(values, "notices", program, { show: show });
}

// A list of the settings with another choice for a program. The usual one is not kept, and the oldest gives way to
// one too many.
function withChoice(values, setting, program, choice) {
    const rules = settingRules[setting], others = values[setting].filter(one => one.name !== program);
    const usual = Object.keys(choice).every(name => choice[name] === rules.each[name].value);
    return (usual ? others : others.concat(Object.assign({ name: program }, choice))).slice(-rules.most);
}

/**
 * Returns the text of a settings file with the settings called `names` as the text `before` has them, usual ones left
 * out as there. It is `before` itself when nothing else has changed since, and null for a file that is broken.
 */
function restored(text, before, names) {
    const found = text.trim() ? objectIn(text) : {}, old = before.trim() ? objectIn(before) : {};
    if (!found || !old)
        return null;
    for (const name of names) {
        delete found[name];
        if (name in old)
            found[name] = old[name];
    }
    const all = Object.keys(Object.assign({}, found, old));
    return all.every(name => JSON.stringify(found[name]) === JSON.stringify(old[name])) ? before
        : JSON.stringify(found, null, 4) + "\n";
}

/** Whether a pointing device with this name can have settings of its own. */
function isDeviceName(name) {
    return deviceName.test(name);
}

/**
 * Returns what is wrong in a list of a settings file that `changes` would write and that is kept whole, or an empty
 * text.
 */
function mistake(text, changes) {
    const found = text.trim() ? objectIn(text) : {};
    for (const key of found ? Object.keys(changes) : []) {
        const rule = settingRules[key];
        const problem = rule?.whole ? check({ [key]: found[key] }, { [key]: rule }).problems[0] : undefined;
        if (problem)
            return problem;
    }
    return "";
}

/**
 * Returns the text of a settings file with some values changed. What MGEM does
 * not know stays in it, also in an entry of a list, which is known by its name.
 * Returns null for a file that is broken, or that has a mistake in a list that is
 * to be changed and kept whole, so that what someone wrote is not lost.
 */
function changed(text, changes) {
    const found = text.trim() ? objectIn(text) : {};
    if (!found || mistake(text, changes) !== "")
        return null;
    for (const [key, value] of Object.entries(changes)) {
        const before = Array.isArray(found[key]) ? found[key] : [];
        found[key] = settingRules[key]?.each
            ? value.map(entry => Object.assign({}, before.find(old => old?.name === entry.name), entry)) : value;
    }
    return JSON.stringify(found, null, 4) + "\n";
}
