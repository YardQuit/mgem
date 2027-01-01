// SPDX-License-Identifier: GPL-3.0-or-later
// Reads the settings file and theme files, both JSON, and checks what they say.
// A theme may come from anyone, and other programs' settings are made from it, so
// nothing passes on unchecked.
.pragma library
.import Mgem.Toolkit as Toolkit
.import "Depth.js" as Depth
.import "Names.js" as Names
.import "ProgramGroups.js" as ProgramGroups
.import "StripLayouts.js" as StripLayouts
.import "WindowSizes.js" as WindowSizes

const colour = /^#[0-9a-fA-F]{6}$/;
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

// A rule of a text that is one of a few words, which its words are for. None may hold what a pattern reads as more.
function oneOf(value, ...words) {
    return { value: value, words: words, form: new RegExp(`^(${words.join("|")})$`) };
}

// A rule of a colour of one's own, or one of the words.
function colourOr(value, ...words) {
    return { value: value, words: words, form: new RegExp(`^(${words.join("|")}|#[0-9a-fA-F]{6})$`),
        says: "a colour written as #rrggbb" };
}

// The name of a font, or empty for the one that would be used anyway.
const ownFont = { value: "", form: /^[^\x00-\x1f\x7f"\\]{0,100}$/,
    says: "the name of a font, up to 100 signs without \" and \\, or empty" };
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
    theme: {
        value: "green", form: themeId,
        says: "the file name of a theme without .json, as \"mgem theme\" lists them"
    },
    dark: { value: false },
    deskColour: colourOr("theme", "theme"),
    accentColour: colourOr("theme", "theme"),
    font: { value: "Cascadia Mono NF", form: plain, says: "the name of a font, 1 to 100 signs without \" and \\" },
    fontSize: { value: 14, from: 10, to: 20 },
    // The menu bar, terminals and programs that want a fixed width go by the two above unless these say otherwise.
    barFont: ownFont,
    barFontSize: ownSize,
    terminalFont: ownFont,
    terminalFontSize: ownSize,
    fixedFont: ownFont,
    fixedFontSize: ownSize,
    // Without a font here, programs keep the one for documents that they had before MGEM, and its size.
    documentFont: ownFont,
    documentFontSize: ownSize,
    // What stands for the first menu of the bar: MGEM's logo, its name, Desk, or both. Older settings have only whether
    // it is the name.
    firstMenu: Object.assign(oneOf("logo", "logo", "name", "both"),
        { older: found => found?.deskWord === true ? "name" : undefined }),
    // Where the parts of the menu bar are. Those of one zone stand in the order they have here. A part that is not
    // named is at the right, such as an applet that is new. A gap is empty room, and is there only where it is named.
    barParts: {
        value: [], most: 64, each: { name: { value: "", form: barPart }, zone: oneOf("right", ...barZones) },
        says: 'a list of up to 64 parts of the menu bar, in their order: {"name": "clock" or "applet:FOLDER",'
            + ' "zone": "left", "centre", "right" or "hidden"}'
    },
    // What older settings leave out of the bar. barParts goes before it, part by part.
    barHidden: {
        value: "", form: barNames,
        says: "parts of the menu bar with commas between, such as volume,clock, or empty"
    },
    // Where the icons of programs in the background are, for those that are not in the menu bar: in the list behind
    // its arrow, or nowhere.
    background: {
        value: [], most: 64,
        each: { name: { value: "", form: programKey }, place: oneOf("bar", "bar", "list", "hidden") },
        says: 'a list of up to 64 programs: {"name": the program and its id, "place": "bar", "list" or "hidden"}'
    },
    // Whether only critical notices of programs come on the screen.
    notDisturbed: { value: false },
    // What becomes of the notices of a program that are not shown as they come: only kept, or not even that.
    notices: {
        value: [], most: 64,
        each: { name: { value: "", form: programKey }, show: oneOf("yes", "yes", "keep", "never") },
        says: 'a list of up to 64 programs: {"name": its id or what it calls itself, "show": "yes", "keep" or "never"}'
    },
    corners: { value: 9, from: 0, to: 20 },
    // Shadows, dimming and the gap around windows, where they are not as usual.
    depth: {
        value: [], each: Depth.entryRules, most: 8, olderRules: Depth.olderRules, older: Depth.older,
        says: 'a list of up to 8: {"name": "light" or "dark", also "-desktop", "-strip" or "-grid" after it,'
            + ' "shadow", "others", "behind": 0 to 60, "gap": 0 to 8, each only where it is wanted}'
    },
    iconSize: { value: 48, from: 32, to: 96 },
    sheets: { value: 2, from: 1, to: 3 },
    gap: { value: 10, from: 0, to: 32 },
    stripTitles: { value: true },
    gridTitles: { value: true },
    stripWindows: stripWindows,
    // The screens whose number is not the one above, by name.
    stripScreens: {
        value: [], each: screenRules, most: 16,
        says: 'a list of up to 16 screens: {"name": as screens.json has it, "windows": 1 to 6}'
    },
    // The saved layouts, and the workspaces that use one in place of that number.
    stripLayouts: {
        value: [], each: layoutRules, most: StripLayouts.most,
        says: `a list of up to ${StripLayouts.most} layouts: {"name": up to ${Names.longest} signs that do not`
            + ` begin with - or a space, "widths": up to ${StripLayouts.places} whole percents, each`
            + ` ${StripLayouts.least} or more, that make 100, and where wanted "programs", "below" and "stacks",`
            + ' as the window for layouts writes them}'
    },
    stripUses: {
        value: [], each: useRules, most: 9,
        says: 'a list of up to 9: {"name": "1" to "9", the workspace, "layout": the name of a saved layout}'
    },
    // The sizes of one's own for a window, such as "1000x700", and whether the last one was measured with the frame.
    // What is \c kept is remembered by a window, and says how it is changed. "mgem set" leaves it alone.
    windowSizes: {
        value: [], each: { name: { value: "", form: { test: WindowSizes.isSize } } }, most: WindowSizes.most,
        says: `a list of up to ${WindowSizes.most} sizes: {"name": "WIDTHxHEIGHT" in pixels, such as "1000x700"}`,
        kept: 'the box that "mgem size" opens'
    },
    sizeFramed: { value: false, kept: 'the box that "mgem size" opens' },
    // The title of the active window: in Desktop, also of dialogs and accessories, and in Strip and Grid.
    titleStyle: oneOf("lines", ...Toolkit.Titles.names()),
    tiledTitleStyle: oneOf("ink", ...Toolkit.Titles.names()),
    activeFrame: { value: true },
    frameColour: colourOr("theme", "theme", "ink"),
    otherFrames: colourOr("theme", "theme", "ink", "none"),
    // Whether a stack is still one with a single window left, and its workspace remembers it when that closes.
    stacksStay: { value: false },
    // The title of a stack: the part of the window in front, and those of the others.
    stackActive: colourOr("theme", "theme", "ink"),
    stackOther: colourOr("theme", "theme", "ink"),
    frameWidth: { value: 3, from: 1, to: 8 },
    wallpaper: { value: "", form: path, says: "the path of a picture, / and up to 4000 signs after it, or empty" },
    wallpaperToned: { value: false },
    // Whether MGEM's login screen has the person's colours when the person is chosen there.
    loginColours: { value: true },
    // The window with the programs: whether its list is shown, the collections, and the programs that were put in
    // another category than their own.
    programList: { value: false },
    // Lists of what a person made are \c whole: one that cannot all be read is not written over.
    collections: {
        value: [], each: collectionRules, most: ProgramGroups.most, whole: true,
        says: `a list of up to ${ProgramGroups.most} collections:`
            + ' {"name": its name, "programs": a list of ids, each once}'
    },
    programCategories: {
        value: [], each: movedRules, most: ProgramGroups.mostMoved, whole: true,
        says: `a list of up to ${ProgramGroups.mostMoved}: {"name": the id of a program, "category": such as "games"}`
    },
    fileView: oneOf("icons", "icons", "list", "details"),
    fileOrder: oneOf("name", "name", "date", "size", "type"),
    oneClick: { value: false },
    // Pictures of the screen: whether the pointer is in them, whether a window has its frame, and after how many seconds.
    screenshotPointer: { value: false },
    screenshotFrame: { value: true },
    screenshotDelay: { value: 0, from: 0, to: 60 },
    // Whether the pointer is in recordings, which mostly show how something is done.
    recordPointer: { value: true },
    // How a colour is written that is copied, as Picker/ColourForms.js has it.
    pickerForm: oneOf("hex", "hex", "rgb", "hsl", "hsv", "oklch", "unit"),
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
    pointers: {
        value: [], each: pointerRules, most: 64,
        says: 'a list of up to 64 devices: {"name": as Hyprland has it, "pointerSpeed": -10 to 10,'
            + ' "pointerAcceleration", "leftHanded" and "natural": true or false}'
    },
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
    layouts: {
        value: "", form: layouts,
        says: "up to 4 keyboard layouts with commas between, such as us,se or de(nodeadkeys), or empty"
    },
    layoutSwitch: oneOf("", "", "grp:alt_shift_toggle", "grp:ctrl_shift_toggle", "grp:caps_toggle"),
    capsLock: oneOf("", "", "none", "ctrl:nocaps", "caps:escape"),
    composeKey: oneOf("", "", "none", "compose:ralt", "compose:menu"),
    // In minutes, 0 for never.
    mainsDim: { value: 10, from: 0, to: 60 },
    mainsOff: { value: 15, from: 0, to: 60 },
    mainsSleep: { value: 0, from: 0, to: 120 },
    batteryDim: { value: 3, from: 0, to: 60 },
    batteryOff: { value: 5, from: 0, to: 60 },
    batterySleep: { value: 15, from: 0, to: 120 },
    powerKey: oneOf("", "", "sleep", "none"),
    // In minutes, on mains and on battery alike.
    lockAfter: { value: 15, from: 0, to: 120 },
    sleepLocks: { value: true },
    fingerUnlock: { value: true },
    lid: oneOf("", "", "none"),
    // Whether the session tells of one's own keys that end soon.
    keyReminder: { value: true },
    // The server that is asked for the keys of others.
    keyServer: {
        value: "hkps://keys.openpgp.org", form: /^hkps?:\/\/[a-z0-9.-]{1,200}(:[0-9]{1,5})?$/,
        says: "the address of a server for keys, such as hkps://keys.openpgp.org"
    },
    // The locale that dates, numbers and money are written by, or empty for that of the session.
    region: { value: "", form: /^(|[a-z]{2,3}_[A-Z]{2})$/, says: "a locale such as sv_SE, or empty" },
    clockHours: oneOf("", "", "12", "24"),
    clockSeconds: { value: false },
    clockDate: { value: true },
    // Without the date the time is shown, whatever this says.
    clockTime: { value: true },
    clockWeek: { value: false },
    weekStart: oneOf("", "", "monday", "saturday", "sunday"),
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

/** Returns the names of the settings, in the order of the table. */
function names() {
    return Object.keys(settingRules);
}

/** Returns the rule of the setting called `name`, or null where there is none. */
function ruleOf(name) {
    return Object.prototype.hasOwnProperty.call(settingRules, name) ? settingRules[name] : null;
}

/** Returns a sentence for each thing that is wrong in `value` as the setting called `name`. */
function problemsOf(name, value) {
    return check({ [name]: value }, { [name]: settingRules[name] }).problems;
}

/** Returns the values of a setting that can be listed: its words, or true and false, and otherwise none. */
function wordsOf(name) {
    const rule = settingRules[name];
    return rule.words ?? (typeof rule.value === "boolean" ? ["true", "false"] : []);
}

/** Returns what the setting called `name` can be, in words that end a sentence such as "It is ...". */
function right(name) {
    const rule = settingRules[name];
    if (typeof rule.value === "number")
        return `a whole number from ${rule.from} to ${rule.to}` + (rule.off ? ", or 0" : "");
    const all = wordsOf(name).map(word => word === "" ? '""' : word);
    if (rule.says)
        all.push(rule.says);
    const last = all.pop() ?? "";
    return all.length ? `${all.join(", ")} or ${last}` : last;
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
        "bluetooth", "network", "volume", "battery", "clock"];
}

// A part that came later stands at first beside the one it belongs with, also in a bar that has been arranged. One that
// stands beside another of these comes after it here.
const beside = { network: "volume", bluetooth: "network" };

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
    const unsaid = parts.filter(part => !values.barParts.some(one => one.name === part));
    const shownIn = part => barZones.find(zone => zone !== "hidden" && layout[zone].includes(part));
    // Before the part `by` where the zone has it, else before the first that it usually stands before.
    const put = (part, zone, by) => {
        let at = layout[zone].indexOf(by);
        if (at < 0)
            at = layout[zone].findIndex(other => parts.indexOf(other) > parts.indexOf(part));
        layout[zone].splice(at < 0 ? layout[zone].length : at, 0, part);
    };
    for (const part of unsaid.filter(part => !beside[part]))
        put(part, zoneOf(values, part));
    for (const part of Object.keys(beside).filter(part => unsaid.includes(part))) {
        // Where the neighbour is not shown, beside the one that the neighbour belongs with.
        let by = beside[part];
        while (beside[by] && !shownIn(by))
            by = beside[by];
        put(part, zoneOf(values, part) !== "hidden" && shownIn(by) || zoneOf(values, part), by);
    }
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
        const problem = rule?.whole ? problemsOf(key, found[key])[0] : undefined;
        if (problem)
            return problem;
    }
    return "";
}

/**
 * Returns the text of a settings file with some values changed, and those that
 * are undefined taken out. What MGEM does not know stays in it, also in an
 * entry of a list, which is known by its name.
 * Returns null for a file that is broken, or that has a mistake in a list that is
 * to be changed and kept whole, so that what someone wrote is not lost.
 */
function changed(text, changes) {
    const found = text.trim() ? objectIn(text) : {};
    if (!found || mistake(text, changes) !== "")
        return null;
    for (const [key, value] of Object.entries(changes)) {
        const before = Array.isArray(found[key]) ? found[key] : [];
        if (value === undefined)
            delete found[key];
        else
            found[key] = settingRules[key]?.each
                ? value.map(entry => Object.assign({}, before.find(old => old?.name === entry.name), entry)) : value;
    }
    return JSON.stringify(found, null, 4) + "\n";
}
