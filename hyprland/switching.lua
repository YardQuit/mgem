-- SPDX-License-Identifier: GPL-3.0-or-later
--
-- Going from window to window, over all workspaces, by when each was used last. MGEM's list of windows asks for it.

local windows = dofile("/usr/share/mgem/hypr/windows.lua")

local switching = {}

-- Hyprland cuts an event off after 1024 letters, which is room for this many addresses and a few words.
local MOST = 64

-- When each window was used last, by its address: a higher number is later. Hyprland's own order will not do: on the
-- way to a window of another workspace it gives the keyboard to the one used last there, which then seems to be used.
local uses, latest = {}, 0
-- Whether the keyboard only passes through windows now.
local passing = false

local function use(window)
    if not window or passing then return end
    latest = latest + 1
    uses[window.address] = latest
end

--- Calls a function that may give the keyboard to windows on the way to something else, which is not to count as use.
function switching.passing(run)
    passing = true
    run()
    passing = false
end

-- Returns all windows, the last used first. Those that have not been used yet are the last, and after them come the
-- hidden ones, which were put out of the way.
local function by_use()
    local found = hl.get_windows()
    table.sort(found, function(one, other)
        local hidden = mgem.hiding.is_hidden(one)
        if hidden ~= mgem.hiding.is_hidden(other) then return not hidden end
        local first, second = uses[one.address] or 0, uses[other.address] or 0
        if first == second then return one.focus_history_id < other.focus_history_id end
        return first > second
    end)
    return found
end

-- Returns the addresses of the first of some windows as one text.
local function addresses(list)
    local found = {}
    for place = 1, math.min(#list, MOST) do found[place] = list[place].address:gsub("^0x", "") end
    return table.concat(found, " ")
end

--- Tells mgem-shell the windows in the order they were used, by an event. It has their names and places from Hyprland
--- already.
function switching.tell()
    hl.dispatch(hl.dsp.event("mgem-order " .. addresses(by_use())))
end

--- Has a window come back if it is hidden, shows its workspace, brings the window to the front, also of its stack, and
--- gives it the keyboard. It is named by its address. One that is gone is left out.
function switching.go(address)
    windows.when_free(function()
        local window = hl.get_window("address:" .. address)
        if not window or not window.mapped then return end
        switching.passing(function() mgem.hiding.bring_back(window) end)
        -- In this order, since after a change of what lies on top Hyprland gives the keyboard to the desktop again if
        -- the pointer is there.
        hl.dispatch(hl.dsp.window.alter_zorder({ mode = "top", window = window }))
        switching.passing(function() hl.dispatch(hl.dsp.focus({ window = window })) end)
        use(window)
    end)
end

-- The keys that can be held while one steps, by their names.
local HOLDERS = { "Super_L", "Super_R", "Alt_L", "Alt_R", "Meta_L", "Meta_R", "Control_L", "Control_R" }

local function held()
    for _, key in ipairs(HOLDERS) do
        if hl.is_key_down(key) then return true end
    end
    return false
end

-- What one steps through now: the windows in their `list`, the place `at` in it, and what `hears` of the keys. It is
-- nil when nobody does. The list stays in its order meanwhile.
local stepping = nil

-- Goes to the window that was stepped to.
local function choose()
    local chosen = stepping.list[stepping.at]
    stepping.hears:remove()
    stepping = nil
    hl.dispatch(hl.dsp.event("mgem-stepped"))
    if chosen.mapped then switching.go(chosen.address) end
end

--- Steps to the window that was used before, or with `forward` false the other way. While Super, Alt or Ctrl is held
--- mgem-shell shows the windows, and the one that was stepped to is gone to when the key is let go. Without such a key
--- that is at once.
function switching.step(forward)
    if not stepping then
        local list, used = by_use(), hl.get_active_window()
        if #list == 0 then return end
        for place = #list, MOST + 1, -1 do list[place] = nil end
        -- From the desktop the first is the one that was used last.
        local from = (used and not mgem.desktop_used or not forward) and 1 or 0
        stepping = { list = list, at = from }
        stepping.hears = hl.on("input.keyboard.key", function()
            -- Hyprland still calls a key down that is let go just now.
            hl.timer(function() if stepping and not held() then choose() end end, { timeout = 1, type = "oneshot" })
        end)
    end
    local count = #stepping.list
    for _ = 1, count do
        stepping.at = (stepping.at - 1 + (forward and 1 or -1)) % count + 1
        if stepping.list[stepping.at].mapped then break end
    end
    if not held() then return choose() end
    local at = addresses({ stepping.list[stepping.at] })
    hl.dispatch(hl.dsp.event("mgem-step " .. at .. " " .. addresses(stepping.list)))
end

-- When the files are read anew there are windows already, and Hyprland's order is what is left of theirs.
local there = by_use()
for place = #there, 1, -1 do use(there[place]) end
hl.on("window.active", use)
hl.on("window.close", function(window) uses[window.address] = nil end)

return switching
