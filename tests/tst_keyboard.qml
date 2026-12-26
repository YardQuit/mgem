// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtTest
import "../qml/Mgem/Settings/Keyboard.js" as Keyboard
import "../qml/Mgem/Settings/Look.js" as Look

TestCase {
    name: "Keyboard"

    readonly property string xorg: 'Section "InputClass"\n        Option "XkbLayout" "us,us,se"\n'
        + '        Option "XkbModel" "pc105"\n        Option "XkbVariant" ",altgr-intl,"\nEndSection\n'

    function inUse(settings, computer) {
        return Keyboard.inUse(Look.settings(JSON.stringify(settings)).values, computer);
    }

    function test_computer() {
        compare(Keyboard.computer(xorg, "XKBLAYOUT=de").layouts, ["us", "us(altgr-intl)", "se"]);
        const other = Keyboard.computer("", 'KEYMAP=no\nXKBLAYOUT=no\nXKBVARIANT="nodeadkeys"\nXKBOPTIONS=compose:menu,caps:escape');
        compare(other.layouts, ["no(nodeadkeys)"]);
        compare(other.options, ["compose:menu", "caps:escape"]);
        compare(Keyboard.computer("", "").layouts, ["us"]);
        compare(Keyboard.computer('Option "XkbLayout" "a;b,se"', "").layouts, ["se"], "only names pass");
    }

    function test_the_computers_are_used_at_first() {
        const found = inUse({}, Keyboard.computer(xorg, ""));
        compare(found.layouts.length, 3);
        compare(found.options, ["grp:alt_shift_toggle"], "several layouts can always be switched");
        compare(inUse({}, Keyboard.computer("", "")).options, []);
    }

    function test_settings_replace_only_their_own() {
        const computer = { layouts: ["us", "se"], options: ["grp:shifts_toggle", "caps:escape", "eurosign:e"] };
        compare(inUse({}, computer).options, computer.options);
        compare(inUse({ capsLock: "none" }, computer).options, ["grp:shifts_toggle", "eurosign:e"]);
        const found = inUse({ capsLock: "ctrl:nocaps", layoutSwitch: "grp:caps_toggle", layouts: "no" }, computer);
        compare(found.options, ["eurosign:e", "grp:caps_toggle", "ctrl:nocaps"]);
        compare(found.layouts, ["no"]);
        compare(Keyboard.chosen("capsLock", found.options), "ctrl:nocaps");
        compare(Keyboard.chosen("composeKey", found.options), "none");
    }

    function test_split() {
        const found = Keyboard.split(["us", "us(altgr-intl)", "se"]);
        compare([found.names, found.variants], ["us,us,se", ",altgr-intl,"]);
    }

    function test_setting() {
        const read = text => Look.settings(JSON.stringify({ layouts: text })).values.layouts;
        for (const good of ["", "se", "us,us(altgr-intl),se", "a,b,c,d"])
            compare(read(good), good);
        for (const bad of ["a,", ",a", "a,,b", "a,b,c,d,e", "a b", "a(b", 'a"', "a\n"])
            compare(read(bad), "", bad);
    }

    function test_known() {
        const found = Keyboard.known("! model\n  pc105  Generic\n\n! layout\n  us  English (US)\n  se  Swedish\n"
            + "  custom  A user-defined layout\n\n! variant\n  dvorak  us: English (Dvorak)\n\n! option\n  grp  Switching\n");
        compare(found.map(item => item.value), ["us(dvorak)", "us", "se"]);
        compare(found[0].name, "English (Dvorak)");
    }
}
