-- SPDX-License-Identifier: GPL-3.0-or-later
-- Used by portal_access.sh: which windows permission.lua takes for a question, with a made-up Hyprland and made-up
-- processes. Each has the number 7, and the second one was started later. Returns "own" and "later" where it takes the
-- window of the process that was told of, and that of a later one with its number.
local function taken(between)
    local start, marked, opened = 1, false, nil
    local windows = {
        started = function() return start end,
        tag = function() marked = true end,
        has_tag = function() return false end,
    }
    local hypr = {
        get_windows = function() return {} end,
        on = function(name, call) if name == "window.open" then opened = opened or call end end,
    }
    local world = setmetatable({ hl = hypr, dofile = function() return windows end }, { __index = _G })
    local permission = assert(loadfile("/usr/share/mgem/hypr/permission.lua", "t", world))()
    permission.start({ font_size = 13 })
    permission.expect(7, "")
    start = start + between
    opened({ pid = 7, mapped = true })
    return marked
end

return (taken(0) and "own" or "") .. (taken(1) and " later" or "")
