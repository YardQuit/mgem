// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtTest
import "../qml/Mgem/Hyprland" as Hyprland
import "../qml/Mgem/Hyprland/ScreenRules.js" as Rules

TestCase {
    name: "Screens"

    function screen(width, height, wanted) {
        return { name: "A", width: width, height: height,
            wanted: Object.assign({ on: true, mode: "preferred", scale: 1, turn: 0, x: 0, y: 0 }, wanted) };
    }

    function scales(width, height) {
        const one = screen(width, height);
        return Rules.scalesFor(one, one.wanted);
    }

    function test_connected() {
        const answer = JSON.stringify([
            { name: "DP-1", make: "Maker", model: "Big", width: 3840, height: 2160, x: 10, y: 0, scale: 1.5, transform: 1,
                disabled: false, availableModes: ["3840x2160@60.00Hz", "3840x2160@60.00Hz", "1920x1080@59.94Hz"] },
            { name: "eDP-1", width: 1920, height: 1080, x: -1, y: -1, scale: 0, disabled: true },
            { name: "FALLBACK" }, { name: 'a"b' }]);
        const [big, own, ...rest] = Rules.connected(answer, { "DP-1": { mode: "1920x1080@59.94" } });
        compare(rest.length, 0);
        compare([big.title, big.modes.length, big.wanted.mode, big.wanted.turn], ["Maker Big", 2, "1920x1080@59.94", 1]);
        compare([own.title, own.wanted.on, own.wanted.x, own.wanted.scale], ["eDP-1", false, null, 1]);
        for (const odd of ["", "{", "{}", "[null]"])
            compare(Rules.connected(odd, null), []);
    }

    function test_checked() {
        const good = screen(1, 1).wanted, check = changes => Rules.checked(JSON.stringify({ "DP-1": Object.assign({}, good, changes) }));
        compare(check({})["DP-1"], good);
        compare(Rules.checked(""), {});
        for (const wrong of [{ on: 1 }, { mode: 'x", os.execute("y")' }, { scale: 0 }, { scale: "1" }, { turn: 4 }, { x: 0.5 },
                { y: "1" }, { mode: "1x1" }])
            compare(check(wrong), null, JSON.stringify(wrong));
        compare(Rules.checked(JSON.stringify({ 'a"]': good })), null);
        compare(Rules.checked("[]"), null);
    }

    function test_main() {
        const one = main => Object.assign({}, screen(1, 1).wanted, main === undefined ? {} : { main: main });
        compare(Rules.mainOf(["A", "B"], {}), "A", "the first, until one is chosen");
        compare(Rules.mainOf(["A", "B"], { B: one(true) }), "B");
        compare(Rules.mainOf(["A"], { B: one(true) }), "A", "the chosen one is not there");
        compare(Rules.mainOf([], null), "");
        const read = Rules.checked(JSON.stringify({ A: one(false), B: one(true) }));
        compare([read.A.main, read.B.main], [undefined, true]);
        compare(Rules.checked(JSON.stringify({ A: one("yes") })), null);
        const dock = Rules.merged({ A: one(), B: one(true) }, { A: one(true) });
        compare([dock.A.main, dock.B.main], [true, undefined], "there is one, also when the other is not connected");
        verify(Rules.merged({ B: one(true) }, { A: one() }).B.main, "another change leaves it");
        compare(Rules.connected('[{"name": "B", "scale": 1}]', { B: one(true) })[0].wanted.main, true);
    }

    function test_one_stays_on() {
        verify(!Rules.leavesOne({ A: { on: false } }, ["A"]));
        verify(!Rules.leavesOne({ A: { on: false }, B: { on: true } }, ["A"]), "B is not connected");
        verify(Rules.leavesOne({ A: { on: false } }, ["A", "C"]));
    }

    function test_lua() {
        const text = Rules.lua({ "DP-1": screen(1, 1, { x: -5, scale: 1.25 }).wanted, B: screen(1, 1, { on: false, scale: 2 }).wanted,
            C: screen(1, 1, { x: null }).wanted });
        verify(text.includes('{ output = "DP-1", mode = "preferred", scale = 1.25, transform = 0, position = "-5x0", disabled = false },'));
        verify(/output = "B".* scale = 2, .*disabled = true }/.test(text), "it keeps its scale for when it comes on");
        verify(text.includes('position = "auto"'));
    }

    function test_scales() {
        compare(scales(1920, 1080).map(scale => Math.round(scale * 100)), [100, 125, 150, 167, 200]);
        compare(scales(640, 480), [1]);
        for (const [width, height] of [[1920, 1080], [2560, 1440], [3840, 2160], [1366, 768], [2256, 1504]])
            for (const scale of scales(width, height)) {
                const wide = width / scale, high = height / scale;
                verify(Math.abs(wide - Math.round(wide)) < 1e-6 && Math.abs(high - Math.round(high)) < 1e-6, width + " " + scale);
            }
    }

    function test_placed() {
        const pair = [screen(1920, 1080), screen(1920, 1080, { x: 1920, scale: 1.5 })];
        compare(Rules.sizeOf(pair[1], pair[1].wanted), { width: 1280, height: 720 });
        const left = Rules.placed(pair, 1, -1250, 20, 80);
        compare(left.map(one => [one.wanted.x, one.wanted.y]), [[1280, 0], [0, 0]], "it meets the other, and all begin at 0");
        compare(pair[1].wanted.x, 1920, "what was given is not changed");
        const below = Rules.placed(pair, 1, 5, 1100, 80);
        compare([below[1].wanted.x, below[1].wanted.y], [0, 1080]);
    }

    readonly property var modes: ["2560x1600@165.00", "2560x1600@60.00", "2560x1600@59.94", "2560x1600@48.00",
        "1920x1200@60.00", "1280x800@120.00"]

    function panel(wanted, name) {
        return Object.assign(screen(2560, 1600, wanted), { name: name ?? "eDP-1", modes: modes, internal: name === undefined });
    }

    function rates(wanted, name) {
        const one = panel(wanted, name);
        return Rules.batteryRates(one, one.wanted);
    }

    function test_what_a_screen_can() {
        const found = Rules.connected(JSON.stringify([{ name: "eDP-1", hardwareDetails: { vrrCapable: true } }, { name: "LVDS-1" },
            { name: "DSI-1" }, { name: "DP-1", hardwareDetails: { vrrCapable: "yes" } }, { name: "HDMI-A-1" }]),
            { "eDP-1": { vrr: "full", battery: 60 } });
        compare(found.map(one => one.internal), [true, true, true, false, false]);
        compare(found.map(one => one.canVary), [true, false, false, false, false]);
        compare([found[0].wanted.vrr, found[0].wanted.battery], ["full", 60]);
        compare([found[1].wanted.vrr, found[1].wanted.battery], ["off", 0], "both are off at first");
    }

    function test_checked_refresh() {
        const good = screen(1, 1).wanted;
        const check = changes => Rules.checked(JSON.stringify({ "eDP-1": Object.assign({}, good, changes) }));
        compare(check({ vrr: "off", battery: 0 })["eDP-1"], good, "what is off is not written");
        compare([check({ vrr: "full", battery: 59.94 })["eDP-1"].vrr, check({ battery: 59.94 })["eDP-1"].battery],
            ["full", 59.94]);
        for (const wrong of [{ vrr: 1 }, { vrr: 'x", os.execute("y")' }, { vrr: "toString" }, { battery: "60" },
                { battery: -1 }, { battery: 1001 }, { battery: null }])
            compare(check(wrong), null, JSON.stringify(wrong));
    }

    function test_lua_refresh() {
        const line = wanted => Rules.lua({ A: screen(1, 1, wanted).wanted }).split("\n")[2];
        verify(line({ vrr: "full" }).endsWith("disabled = false, vrr = 2 },"), line({ vrr: "full" }));
        verify(line({ vrr: "always" }).endsWith("disabled = false, vrr = 1 },"));
        for (const off of [{}, { vrr: "off" }])
            verify(!line(off).includes("vrr"), "a setting of one's own stays");
        verify(!line({ battery: 60 }).includes("battery"));
    }

    function test_battery_rates() {
        compare(rates({ mode: "2560x1600@165.00" }), [60, 59.94, 48]);
        compare(rates({}), [60, 59.94, 48], "below the highest where the mode is left to the screen");
        compare(rates({ mode: "2560x1600@60.00" }), [48], "59.94 is not lower than 60 to speak of");
        compare(rates({ mode: "2560x1600@48.00" }), []);
        compare(rates({ mode: "1920x1200@60.00" }), [], "only at the same resolution");
        compare(rates({ mode: "2560x1600@165.00" }, "DP-1"), [], "only the computer's own panel");
    }

    function test_on_battery() {
        const one = panel({ mode: "2560x1600@165.00", battery: 60, scale: 1.25, vrr: "full", x: 4 });
        const other = panel({ mode: "2560x1600@165.00", battery: 60 }, "DP-1");
        const saved = { "eDP-1": one.wanted, "DP-1": other.wanted, "DP-2": panel({}, "DP-2").wanted };
        const low = Rules.onPower(saved, [one, other], true);
        compare(low["eDP-1"], Object.assign({}, one.wanted, { mode: "2560x1600@60.00" }), "nothing else changes");
        compare([low["DP-1"], low["DP-2"]], [other.wanted, saved["DP-2"]]);
        compare(one.wanted.mode, "2560x1600@165.00", "the mode chosen by hand is kept for mains");
        compare(Rules.onPower(saved, [one, other], false), saved);

        const mode = (wanted, connected) => {
            const own = panel(wanted);
            return Rules.onPower({ "eDP-1": own.wanted }, connected ?? [own], true)["eDP-1"].mode;
        };
        compare(mode({ battery: 48 }), "2560x1600@48.00", "also from the mode that the screen chooses");
        compare(mode({ battery: 0 }), "preferred");
        compare(mode({ mode: "2560x1600@165.00", battery: 90 }), "2560x1600@165.00", "a rate the panel does not have");
        compare(mode({ mode: "1920x1200@60.00", battery: 48 }), "1920x1200@60.00", "nor at this resolution");
        compare(mode({ mode: "2560x1600@48.00", battery: 60 }), "2560x1600@48.00", "never higher than on mains");
        compare(mode({ mode: "2560x1600@165.00", battery: 60, on: false }), "2560x1600@165.00");
        compare(mode({ mode: "2560x1600@165.00", battery: 60 }, []), "2560x1600@165.00",
            "what the panel has is not known");
    }

    Hyprland.Settled { id: plug; interval: 60 }
    SignalSpy { id: changes; target: plug; signalName: "valueChanged" }

    function test_a_loose_plug() {
        tryVerify(() => plug.known);
        compare(plug.value, false);
        changes.clear();
        for (let turn = 0; turn < 7; turn++) {
            plug.now = !plug.now;
            wait(10);
        }
        compare(changes.count, 0, "nothing changes while it goes back and forth");
        tryCompare(plug, "value", true);
        compare(changes.count, 1);
        plug.now = false;
        plug.now = true;
        wait(150);
        compare(changes.count, 1, "out and in again is nothing");
    }
}
