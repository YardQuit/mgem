// SPDX-License-Identifier: GPL-3.0-or-later
// What a program tells mgem-shell of its menus, one line of JSON each time, and what is told back.
.pragma library
.import "../Files/Listing.js" as Listing

const mostMenus = 8, mostItems = 60, longestTitle = 20, longestText = 80;
/** How long a line may be. A program that says more is not listened to. */
const longestLine = 200000;

/**
 * Returns the line that tells of a program: its `name`, whether it is `active`, and its `menus`, a list of AppMenu.
 * It has only ASCII letters, so that it can be read in pieces.
 */
function told(name, active, menus) {
    const itemOf = item => ({ text: item.text, keys: item.keys, checked: item.checked, enabled: item.enabled,
        present: item.present, line: item.line, heading: item.heading });
    const menuOf = menu => ({ title: menu.title, role: menu.role, items: Array.from(menu.items).map(itemOf) });
    return JSON.stringify({ name: name, active: active, menus: Array.from(menus).map(menuOf) })
        .replace(/[\x7f-\uffff]/g, sign => "\\u" + sign.charCodeAt(0).toString(16).padStart(4, "0")) + "\n";
}

/** Returns a text as the bar shows it: on one line and with at most `most` letters. */
function text(given, most = longestText) {
    return typeof given === "string" ? Listing.shown(given.slice(0, most)) : "";
}

/** Returns what a line of `told` says, in the same form, or null when it is none. */
function read(line) {
    let found = null;
    try {
        found = JSON.parse(line);
    } catch (error) {
        return null;
    }
    if (!found || text(found.name) === "" || !Array.isArray(found.menus))
        return null;
    const itemOf = item => ({ text: text(item?.text), keys: text(item?.keys), checked: item?.checked === true,
        enabled: item?.enabled === true, present: item?.present === true, line: item?.line === true,
        heading: item?.heading === true });
    const menuOf = menu => ({ title: text(menu?.title, longestTitle), role: text(menu?.role),
        items: (Array.isArray(menu?.items) ? menu.items : []).slice(0, mostItems).map(itemOf) });
    return { name: text(found.name, longestTitle), active: found.active === true, menus: found.menus.slice(0, mostMenus).map(menuOf) };
}

/** Returns the line that tells a program which item was chosen, by the places of the menu and the item in it. */
function choice(menu, item, name) {
    return JSON.stringify({ menu: menu, item: item, text: name }) + "\n";
}

/** Returns the line that asks a program to tell about itself. */
function about() {
    return JSON.stringify({ about: true }) + "\n";
}

/**
 * Returns what a line of `choice` or `about` asks for: "about", or the item of `menus`. It is null when that cannot be
 * chosen now, or is another one than the person saw.
 */
function chosen(line, menus) {
    let found = null;
    try {
        found = JSON.parse(line);
    } catch (error) {
        return null;
    }
    if (found?.about === true)
        return "about";
    if (!Number.isInteger(found?.menu) || !Number.isInteger(found.item))
        return null;
    const item = menus[found.menu]?.items[found.item];
    const usable = item && item.enabled && item.present && !item.line && !item.heading;
    return usable && text(item.text) === found.text ? item : null;
}
