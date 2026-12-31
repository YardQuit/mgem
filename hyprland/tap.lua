-- SPDX-License-Identifier: GPL-3.0-or-later
--
-- One tap of Super alone as the keys of a shortcut.
--
-- Hyprland can bind the letting go of Super, and then sees to much of it: no other key may be down when Super is
-- pressed or let go, nothing happens after one of the shortcuts, on a locked screen, and while a program has all keys.
-- It lets pass a key let go after Super, scrolling, some clicks, and Super held for long. Those are watched here.

local tap = {}

-- For how many milliseconds Super can be held. A tap takes about 100, that of a slow hand up to 300. Who holds Super
-- for longer is thinking of the other key, or has thought better of it. ShortcutRules.js has the same.
local LONGEST = 400
local SIDES = { "Super_L", "Super_R" }

-- The press of Super that may become a tap, or nil.
local press = nil
-- Whether Super was up when the last key was pressed.
local alone = false

-- Returns a number that is another one after each click and each scrolling, or nil while a button is held. mgem-frame
-- counts, as Hyprland's Lua hears nothing of that. Without mgem-frame only clicks end a tap, which Hyprland sees to.
local function touches()
    local frame = hl.plugin and hl.plugin.mgem_frame
    if not frame or not frame.touches then return 0 end
    return frame.touches()
end

local function begin()
    local before = touches()
    if not alone or not before then return end
    local this = { touches = before }
    press = this
    hl.timer(function() if press == this then press = nil end end, { timeout = LONGEST, type = "oneshot" })
end

local watched = false
local function watch()
    if watched then return end
    watched = true
    -- It comes before the shortcuts, with every key of every keyboard. Hyprland does not yet call the key down.
    hl.on("input.keyboard.key", function(_, _, state)
        if state ~= 1 then return end
        press = nil
        alone = not hl.is_key_down("Super_L") and not hl.is_key_down("Super_R")
    end)
    for _, side in ipairs(SIDES) do
        hl.bind("SUPER + " .. side, begin, { description = "mgem: tap", non_consuming = true })
    end
end

--- Has one tap of Super, left or right, do something: a function or one of Hyprland's dispatchers. Programs get the
--- key too, as they do when it is held for a shortcut.
function tap.bind(action, description)
    watch()
    for _, side in ipairs(SIDES) do
        hl.bind("SUPER + " .. side, function()
            if press and press.touches == touches() then hl.dispatch(action) end
        end, { description = description, release = true, non_consuming = true })
    end
end

return tap
