-- SPDX-License-Identifier: GPL-3.0-or-later
--
-- Going from window to window, over all workspaces, by when each was used last. MGEM's list of windows asks for it.

local windows = dofile("/usr/share/mgem/hypr/windows.lua")

local switching = {}

-- Hyprland cuts an event off after 1024 letters, which is room for this many addresses.
local MOST = 64

-- Returns all windows, the last used first. Those that have not been used yet are the last.
local function by_use()
    local found = hl.get_windows()
    table.sort(found, function(one, other) return one.focus_history_id < other.focus_history_id end)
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

--- Shows the workspace of a window, brings the window to the front, also of its stack, and gives it the keyboard. It is
--- named by its address. One that is gone is left out.
function switching.go(address)
    windows.when_free(function()
        local window = hl.get_window("address:" .. address)
        if not window or not window.mapped then return end
        hl.dispatch(hl.dsp.focus({ window = window }))
        hl.dispatch(hl.dsp.window.alter_zorder({ mode = "top", window = window }))
    end)
end

return switching
