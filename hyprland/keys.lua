-- SPDX-License-Identifier: GPL-3.0-or-later
--
-- The shortcuts of MGEM. Each has a name, by which the Shortcuts window changes its keys, and
-- which Hyprland tells of it: "mgem: files". A shortcut without that is one of your own.

local tap = dofile("/usr/share/mgem/hypr/tap.lua")

local keys = {}

-- The usual keys, a list for each name, for a first start. ShortcutRules.js has the same.
keys.usual = {}
for name, wanted in pairs({
    terminal = "SUPER + Return", launch = "SUPER + Space", programs = "SUPER + A", files = "SUPER + F",
    control = "SUPER + C",
    menus = "SUPER + X",
    close = "SUPER + Q", mode = "SUPER + M", titles = "SUPER + B",
    share = "SUPER + W",
    dark = "SUPER + D", float = "SUPER + G",
    whole_screen = { "SUPER + Z", "SUPER + F11" }, in_window = { "SUPER + SHIFT + Z", "SUPER + SHIFT + F11" },
    window_next = "SUPER + Tab", window_previous = "SUPER + SHIFT + Tab",
    window_hide = "SUPER + N", window_show_hidden = "SUPER + SHIFT + N",
    stack = "SUPER + S", stack_previous = "ALT + H", stack_next = "ALT + L",
    screenshot = "SUPER + SHIFT + P", record_part = "SUPER + SHIFT + Print",
    picture_part = "Print", picture_window = "SHIFT + Print", picture_screen = "SUPER + Print",
    page_down = "SUPER + V", page_up = "SUPER + SHIFT + V",
    lock = "SUPER + Escape", leave = "SUPER + SHIFT + E",
    louder = "XF86AudioRaiseVolume", quieter = "XF86AudioLowerVolume", mute = "XF86AudioMute",
    microphone = "XF86AudioMicMute", brighter = "XF86MonBrightnessUp", darker = "XF86MonBrightnessDown",
}) do
    keys.usual[name] = type(wanted) == "table" and wanted or { wanted }
end

local run = hl.dsp.exec_cmd
local output, input = "@DEFAULT_AUDIO_SINK@", "@DEFAULT_AUDIO_SOURCE@"
local light = "brightnessctl --class=backlight --exponent=4 --min-value=2 set "

-- Asks mgem-shell to suspend, restart or shut down the computer, which asks first where the menu does.
local function computer(what)
    return run("quickshell ipc --path /usr/share/mgem/apps/shell.qml call power choose " .. what)
end

-- What each does, and how its keys behave.
local actions = {
    terminal = { run("mgem terminal") },
    launch = { run("mgem launch") },
    menus = { function() mgem.menus() end },
    programs = { run("mgem-programs") },
    files = { run("mgem-files") },
    control = { run("mgem-control") },
    notices = { run("mgem-notices") },
    close = { hl.dsp.window.close() },
    mode = { function() mgem.next() end },
    titles = { run("mgem titles") },
    share = { function() mgem.share() end },
    float = { function() mgem.float() end },
    window_size = { run("mgem size") },
    whole_screen = { function() mgem.fullscreen.whole() end },
    in_window = { function() mgem.fullscreen.within() end },
    -- Told to mgem-shell without a program between them, which would take longer than the change itself.
    dark = { hl.dsp.global("mgem:dark") },
    window_next = { function() mgem.switching.step(true) end, { repeating = true } },
    window_previous = { function() mgem.switching.step(false) end, { repeating = true } },
    window_hide = { function() mgem.hiding.hide() end },
    window_show_hidden = { function() mgem.hiding.bring_back_all() end },
    stack = { function() mgem.stacks.toggle() end },
    stack_previous = { function() return mgem.stacks.turn(false) end },
    stack_next = { function() return mgem.stacks.turn(true) end },
    screenshot = { run("mgem-screenshot") },
    picture_part = { run("mgem-screenshot part") },
    picture_window = { run("mgem-screenshot window") },
    picture_screen = { run("mgem-screenshot screen") },
    pick_colour = { run("mgem-picker pick") },
    -- To the window in use, without the modifiers that are held for it.
    page_down = { hl.dsp.send_shortcut({ mods = "", key = "Next" }), { repeating = true } },
    page_up = { hl.dsp.send_shortcut({ mods = "", key = "Prior" }), { repeating = true } },
    -- Each of them ends the recording that is made.
    record_part = { run("mgem-screenshot record part") },
    record_window = { run("mgem-screenshot record window") },
    record_screen = { run("mgem-screenshot record screen") },
    leave = { hl.dsp.exit() },
    suspend = { computer("suspend") },
    restart = { computer("reboot") },
    shut_down = { computer("poweroff") },
    -- On a locked screen too: it brings back a lock screen that has gone.
    lock = { run("mgem-lock"), { locked = true } },
    -- The keys for sound and brightness work on a locked screen too.
    louder = { run("wpctl set-mute " .. output .. " 0; wpctl set-volume -l 1 " .. output .. " 5%+"),
        { locked = true, repeating = true } },
    quieter = { run("wpctl set-volume " .. output .. " 5%-"), { locked = true, repeating = true } },
    mute = { run("wpctl set-mute " .. output .. " toggle"), { locked = true } },
    -- Nobody opens the microphone of a locked computer.
    microphone = { run("wpctl set-mute " .. input .. ' $(hyprctl -j locked | grep -q true && echo 1 || echo toggle)'),
        { locked = true } },
    -- Even steps for the eye. The lowest is very dim, but not off.
    brighter = { run(light .. "5%+"), { locked = true, repeating = true } },
    darker = { run(light .. "5%-"), { locked = true, repeating = true } },
}

-- These have none until the person gives them one.
keys.usual.notices, keys.usual.window_size, keys.usual.pick_colour = {}, {}, {}
keys.usual.record_window, keys.usual.record_screen = {}, {}
keys.usual.suspend, keys.usual.restart, keys.usual.shut_down = {}, {}, {}

local steps = { left = { -40, 0 }, right = { 40, 0 }, up = { 0, -40 }, down = { 0, 40 } }
-- Each has a letter beside its arrow, as in vi.
local letters = { left = "H", down = "J", up = "K", right = "L" }
for side, step in pairs(steps) do
    local function beside(held) return { held .. side, held .. letters[side] } end
    keys.usual["focus_" .. side] = beside("SUPER + ")
    actions["focus_" .. side] = { hl.dsp.focus({ direction = side }) }
    keys.usual["move_" .. side] = beside("SUPER + SHIFT + ")
    actions["move_" .. side] = { function() mgem.move(side) end }
    keys.usual["stack_" .. side] = beside("SUPER + ALT + ")
    actions["stack_" .. side] = { function() mgem.stacks.move(side) end }
    keys.usual["size_" .. side] = beside("SUPER + CTRL + ")
    actions["size_" .. side] = { hl.dsp.window.resize({ x = step[1], y = step[2], relative = true }),
        { repeating = true } }
end
for workspace = 1, 9 do
    keys.usual["go_" .. workspace] = { "SUPER + " .. workspace }
    actions["go_" .. workspace] = { hl.dsp.focus({ workspace = workspace }) }
    keys.usual["send_" .. workspace] = { "SUPER + SHIFT + " .. workspace }
    actions["send_" .. workspace] = { hl.dsp.window.move({ workspace = workspace }) }
end

-- A key that Hyprland does not know leaves the others as they are. "SUPER" is one tap of Super alone.
local function bind(name, wanted, action, options)
    local given = { description = "mgem: " .. name }
    for option, value in pairs(options or {}) do given[option] = value end
    if wanted == "SUPER" then return tap.bind(action, given.description) end
    if not pcall(hl.bind, wanted, action, given) then print("mgem: there is no key " .. wanted) end
end

-- The keys of one name. A file made before there were lists has a text for each name, and one
-- ending in "_too" for the second key of some.
local function wantedFor(saved, name)
    local list = (saved.lists or {})[name]
    if list then return list end
    local texts, usual = saved.keys or {}, keys.usual[name]
    return { texts[name] or usual[1], texts[name .. "_too"] or usual[2] }
end

-- Returns what is in a file of the form that keys.start wants, as an error would leave the desktop without keys.
local function checked(saved)
    local function entries(list) return pairs(type(list) == "table" and list or {}) end
    local all = { keys = {}, lists = {}, own = {} }
    for name, wanted in entries(saved.keys) do
        if type(wanted) == "string" then all.keys[name] = wanted end
    end
    for name, list in entries(saved.lists) do
        local texts = type(list) == "table"
        for _, wanted in entries(list) do texts = texts and type(wanted) == "string" end
        if texts then all.lists[name] = list end
    end
    for _, own in entries(saved.own) do
        if type(own) == "table" and type(own.keys) == "string" and type(own.command) == "string" then
            all.own[#all.own + 1] = own
        end
    end
    return all
end

local way_back = nil

-- Binds the keys that open the usual settings, or binds them anew. They are the way back for someone who has no other
-- key left, so no setting changes them, and they are this computer's while a program has all other keys. It
-- needs neither mgem-shell nor the look that was chosen.
function keys.bind_way_back()
    if way_back then pcall(way_back.remove, way_back) end
    way_back = hl.bind("SUPER + CTRL + SHIFT + BackSpace", run("mgem-control --usual"),
        { description = "mgem: usual", dont_inhibit = true, submap_universal = true })
end

-- Binds everything. `saved` is what mgem-shell made from shortcuts.json: `lists` of keys by name,
-- and `own`, one for each of its keys, with `keys` and `command`.
function keys.start(saved)
    saved = checked(saved)
    for name, action in pairs(actions) do
        -- The same keys twice would do it twice.
        local done = { [""] = true }
        for _, wanted in ipairs(wantedFor(saved, name)) do
            if not done[wanted:lower()] then bind(name, wanted, action[1], action[2]) end
            done[wanted:lower()] = true
        end
    end
    for _, own in ipairs(saved.own) do
        if own.keys ~= "" then bind("own", own.keys, run(own.command)) end
    end
    -- These stay as they are. What the power key does is set in the Control Panel. Without that
    -- logind sees to it, and this does nothing. It is this computer's also while a program has all other keys.
    bind("power", "XF86PowerOff", run("quickshell ipc --path /usr/share/mgem/apps/shell.qml call power key"),
        { locked = true, dont_inhibit = true })
    bind("drag", "SUPER + mouse:272", hl.dsp.window.drag(), { mouse = true })
    bind("stretch", "SUPER + mouse:273", hl.dsp.window.resize(), { mouse = true })
    keys.bind_way_back()
end

return keys
