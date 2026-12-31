-- SPDX-License-Identifier: GPL-3.0-or-later
--
-- Hiding windows. Hyprland cannot minimize one, so a hidden window is on a special workspace that is never shown. Its
-- own workspace is kept in a tag of it, and what it had of place and size in others. So a hidden window is known by
-- where it is, also when this is read again, and comes back even where a tag has gone.

local windows = dofile("/usr/share/mgem/hypr/windows.lua")
local floating = dofile("/usr/share/mgem/hypr/floating.lua")

local hiding = {}

-- WindowRules.js has the same name.
local PLACE = "mgem-hidden"
local WORKSPACE = "special:" .. PLACE

-- The tag with the name of the workspace that a window is from.
local from_form = "^mgem%-from_(.+)$"

--- Whether a window is hidden.
function hiding.is_hidden(window)
    return window.workspace ~= nil and window.workspace.name == WORKSPACE
end

-- Returns the windows that come and go with one: what the same program has on the same workspace, if either is a
-- dialog, which would be left without its window or the window without an answer. Of a stack it is the one in front.
local function company(window)
    local function small(one) return windows.has_tag(one, "mgem-small") end
    local found = { window }
    for _, one in ipairs(hl.get_workspace_windows(window.workspace.name)) do
        if one ~= window and one.pid == window.pid and (small(one) or small(window)) and windows.in_front(one)
            and not one.pinned then
            table.insert(found, one)
        end
    end
    return found
end

local function move(window, workspace)
    -- Hyprland takes a name that is not a number for one only with this before it.
    if not workspace:match("^%d+$") and not workspace:match("^special") then workspace = "name:" .. workspace end
    hl.dispatch(hl.dsp.window.move({ workspace = workspace, follow = false, window = window }))
end

local function hide(window)
    local workspace, closed_up = window.workspace.name, nil
    if not window.floating then
        closed_up = floating.leaves(window)
    elseif (window.fullscreen or 0) == 0 then
        windows.keep_place(window)
    end
    for _, one in ipairs(windows.together(window)) do windows.tag(one, "mgem-from_" .. workspace) end
    move(window, WORKSPACE)
    if closed_up then closed_up() end
end

-- Returns the workspace that a hidden window is from, and forgets it, or the one in use where that is not known.
local function take_from(window)
    local from
    for _, one in ipairs(windows.together(window)) do
        for _, tag in ipairs(one.tags or {}) do
            local name = tag:match(from_form)
            if name then
                from = name
                windows.untag(one, tag)
            end
        end
    end
    return from or hl.get_active_workspace().name
end

local function bring_back(window)
    local workspace = take_from(window)
    if not window.floating then
        return floating.returns(window, workspace, function() move(window, workspace) end)
    end
    local place
    for _, one in ipairs(windows.together(window)) do place = windows.take_place(one) or place end
    move(window, workspace)
    if place then windows.put(window, place) end
    -- The screen that it had this place on may be gone.
    windows.bring_back(window)
end

--- Hides a window, by default the one in use, with its dialogs, and its stack as one. A pinned one stays, since it is
--- on every workspace.
function hiding.hide(window)
    window = window or hl.get_active_window()
    -- From the menu it waits, so that the next window gets the keyboard.
    windows.when_free(function()
        if not window or not window.mapped or window.pinned or hiding.is_hidden(window) then return end
        for _, one in ipairs(company(window)) do hide(one) end
    end)
end

--- Has a window that is hidden come back to its workspace, place and size, with its dialogs. Others stay as they are.
function hiding.bring_back(window)
    if not hiding.is_hidden(window) then return end
    for _, one in ipairs(company(window)) do bring_back(one) end
end

--- Has all hidden windows come back. The workspace and the window in use stay that, with the window in front. Where
--- there was none in use, one that has come back is.
function hiding.bring_back_all()
    windows.when_free(function()
        local workspace, used = hl.get_active_workspace(), hl.get_active_window()
        mgem.switching.passing(function()
            for _, window in ipairs(hl.get_workspace_windows(WORKSPACE)) do
                if hiding.is_hidden(window) and windows.in_front(window) then bring_back(window) end
            end
            hl.dispatch(hl.dsp.focus({ workspace = workspace }))
        end)
        -- With all hidden there was none in use.
        used = used or workspace.last_window
        if used then mgem.switching.go(used.address) end
    end)
end

--- Begins to look after the hidden windows. `look` is as in mgem.lua.
function hiding.start(look)
    windows.start(look)
    -- Hyprland shows their workspace when a program asks for the keyboard for one of them. That one comes back instead.
    hl.on("workspace.special_active", function(workspace)
        if not workspace or workspace.name ~= WORKSPACE then return end
        hl.timer(function()
            local window = hl.get_active_window()
            hl.dispatch(hl.dsp.workspace.toggle_special(PLACE))
            if window and hiding.is_hidden(window) then mgem.switching.go(window.address) end
        end, { timeout = 1, type = "oneshot" })
    end)
end

return hiding
