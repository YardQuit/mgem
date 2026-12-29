-- SPDX-License-Identifier: GPL-3.0-or-later
--
-- The shortcuts of MGEM. Each has a name, by which the Shortcuts window changes its keys, and
-- which Hyprland tells of it: "mgem: files". A shortcut without that is one of your own.

local keys = {}

-- The usual keys, for a first start. ShortcutRules.js has the same.
keys.usual = {
    terminal = "SUPER + Return", launch = "SUPER + Space", programs = "SUPER + A", files = "SUPER + F",
    control = "SUPER + C", demo = "SUPER + D",
    close = "SUPER + Q", mode = "SUPER + M", titles = "SUPER + B",
    lock = "SUPER + Escape", leave = "SUPER + SHIFT + E",
    louder = "XF86AudioRaiseVolume", quieter = "XF86AudioLowerVolume", mute = "XF86AudioMute",
    microphone = "XF86AudioMicMute", brighter = "XF86MonBrightnessUp", darker = "XF86MonBrightnessDown",
}

local run = hl.dsp.exec_cmd
local output, input = "@DEFAULT_AUDIO_SINK@", "@DEFAULT_AUDIO_SOURCE@"
local light = "brightnessctl --class=backlight --exponent=4 --min-value=2 set "

-- What each does, and how its keys behave.
local actions = {
    terminal = { run("mgem terminal") },
    launch = { run("mgem launch") },
    programs = { run("mgem-programs") },
    files = { run("mgem-files") },
    control = { run("mgem-control") },
    demo = { run("mgem-demo") },
    close = { hl.dsp.window.close() },
    mode = { function() mgem.next() end },
    titles = { run("mgem titles") },
    leave = { hl.dsp.exit() },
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

local steps = { left = { -40, 0 }, right = { 40, 0 }, up = { 0, -40 }, down = { 0, 40 } }
-- Each has a letter beside its arrow, as in vi. The name of that shortcut ends in "too".
local letters = { left = "H", down = "J", up = "K", right = "L" }
for side, step in pairs(steps) do
    for ending, key in pairs({ [side] = side, [side .. "_too"] = letters[side] }) do
        keys.usual["focus_" .. ending] = "SUPER + " .. key
        actions["focus_" .. ending] = { hl.dsp.focus({ direction = side }) }
        keys.usual["move_" .. ending] = "SUPER + SHIFT + " .. key
        actions["move_" .. ending] = { hl.dsp.window.move({ direction = side }) }
        keys.usual["size_" .. ending] = "SUPER + CTRL + " .. key
        actions["size_" .. ending] = { hl.dsp.window.resize({ x = step[1], y = step[2], relative = true }),
            { repeating = true } }
    end
end
for workspace = 1, 9 do
    keys.usual["go_" .. workspace] = "SUPER + " .. workspace
    actions["go_" .. workspace] = { hl.dsp.focus({ workspace = workspace }) }
    keys.usual["send_" .. workspace] = "SUPER + SHIFT + " .. workspace
    actions["send_" .. workspace] = { hl.dsp.window.move({ workspace = workspace }) }
end

-- A key that Hyprland does not know leaves the others as they are.
local function bind(name, wanted, action, options)
    local given = { description = "mgem: " .. name }
    for option, value in pairs(options or {}) do given[option] = value end
    if not pcall(hl.bind, wanted, action, given) then print("mgem: there is no key " .. wanted) end
end

-- Binds everything. `saved` is what mgem-shell made from shortcuts.json: `keys` by name, where an
-- empty text is no key, and `own`, each with its `keys` and `command`.
function keys.start(saved)
    for name, action in pairs(actions) do
        local wanted = (saved.keys or {})[name] or keys.usual[name]
        if wanted ~= "" then bind(name, wanted, action[1], action[2]) end
    end
    for _, own in ipairs(saved.own or {}) do
        if own.keys ~= "" then bind("own", own.keys, run(own.command)) end
    end
    -- These stay as they are. What the power key does is set in the Control Panel. Without that
    -- logind sees to it, and this does nothing.
    bind("power", "XF86PowerOff", run("quickshell ipc --path /usr/share/mgem/apps/shell.qml call power key"),
        { locked = true })
    bind("drag", "SUPER + mouse:272", hl.dsp.window.drag(), { mouse = true })
    bind("stretch", "SUPER + mouse:273", hl.dsp.window.resize(), { mouse = true })
end

return keys
