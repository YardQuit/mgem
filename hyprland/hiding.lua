-- SPDX-License-Identifier: GPL-3.0-or-later
--
-- Hiding windows. Hyprland cannot minimize one, so a hidden window is on a special workspace that is never shown. Its
-- own workspace is kept in a tag of it, and what it had of place and size in others. So a hidden window is known by
-- where it is, also when this is read again, and comes back even where a tag has gone.

local windows = dofile("/usr/share/mgem/hypr/windows.lua")
local floating = dofile("/usr/share/mgem/hypr/floating.lua")

local hiding = {}

-- WindowRules.js has the same name.
local WORKSPACE = "special:mgem-hidden"

-- The tag with the name of the workspace that a window is from.
local from_form = "^mgem%-from_(.+)$"
-- That with the address of the window that one was hidden with.
local with_form = "^mgem%-with_(0x%x+)$"

--- Whether a window is hidden.
function hiding.is_hidden(window)
    return window.workspace ~= nil and window.workspace.name == WORKSPACE
end

-- Returns the windows to hide with one, itself among them. A dialog is of no use without its window, nor the window
-- while a dialog waits for an answer. Hyprland does not say which window a dialog belongs to: with one window of the
-- program on the workspace it is that. With several their dialogs stay, and a dialog takes the one along that was used
-- last. Of a stack it is the one in front.
local function company(window)
    local function small(one) return windows.has_tag(one, "mgem-small") end
    local others, dialogs = {}, {}
    for _, one in ipairs(hl.get_workspace_windows(window.workspace.name)) do
        if one.pid == window.pid and windows.in_front(one) and not one.pinned then
            table.insert(small(one) and dialogs or others, one)
        end
    end
    if #others == 0 then return { window } end
    if #others == 1 then
        table.insert(dialogs, others[1])
        return dialogs
    end
    if not small(window) then return { window } end
    table.sort(others, function(one, other) return one.focus_history_id < other.focus_history_id end)
    return { window, others[1] }
end

local function move(window, workspace)
    -- Without this before it Hyprland takes some names, such as "empty", for something else.
    if not workspace:match("^%d+$") and not workspace:match("^special:") then workspace = "name:" .. workspace end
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
    local from = windows.take_tags(windows.together(window), from_form)[1]
    return from and from[1] or hl.get_active_workspace().name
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

-- Closes the workspace of the hidden windows where Hyprland shows it.
local function put_away()
    for _, monitor in ipairs(hl.get_monitors()) do
        local shown = monitor.active_special_workspace
        if shown and shown.name == WORKSPACE then monitor:set_special_workspace(nil) end
    end
end

-- The window that was hidden while something else had the keyboard alone. When that lets go, Hyprland gives the keyboard
-- to it as if nothing had happened.
local still_used = nil

-- Forgets it a moment after that.
local function forget()
    local taken = windows.keyboard_taken()
    hl.timer(taken and forget or function() still_used = nil end, { timeout = 100, type = "oneshot" })
end

--- Hides a window with its dialogs, and its stack as one. By default it is the one in use, and none while the desktop
--- has the keyboard. A pinned one stays, since it is on every workspace.
function hiding.hide(window)
    window = window or not mgem.desktop_used and hl.get_active_window()
    -- From the menu it waits, so that the next window gets the keyboard.
    windows.when_free(function()
        if not window or not window.mapped or window.pinned or hiding.is_hidden(window) then return end
        local together = company(window)
        for _, one in ipairs(together) do
            hide(one)
            if #together > 1 then windows.tag(one, "mgem-with_" .. window.address) end
        end
        local used = hl.get_active_window()
        if used and hiding.is_hidden(used) then
            still_used = used
            forget()
        end
    end)
end

--- To be called when Hyprland may have given the keyboard to a window that was hidden while something else had it alone.
--- The next one gets it then. Returns whether that was so.
function hiding.let_go()
    local window = still_used
    if not window or not window.mapped or not hiding.is_hidden(window) then return false end
    still_used = nil
    put_away()
    -- Hyprland looks for the next one only when the window in use goes from the workspace that is shown.
    move(window, hl.get_active_workspace().name)
    mgem.switching.passing(function() hl.dispatch(hl.dsp.focus({ window = window })) end)
    move(window, WORKSPACE)
    return true
end

--- Has a window that is hidden come back to its workspace, place and size, with those that were hidden with it. Others
--- stay as they are.
function hiding.bring_back(window)
    if not hiding.is_hidden(window) then return end
    still_used = nil
    local with = windows.take_tags(windows.together(window), with_form)[1]
    bring_back(window)
    if not with then return end
    for _, one in ipairs(hl.get_workspace_windows(WORKSPACE)) do
        if windows.has_tag(one, "mgem-with_" .. with[1]) then
            windows.take_tags({ one }, with_form)
            bring_back(one)
        end
    end
end

--- Has all hidden windows come back. The workspace and the window in use stay that, with the window in front. Where
--- there was none in use, one that has come back is.
function hiding.bring_back_all()
    windows.when_free(function()
        local workspace, used, back = hl.get_active_workspace(), hl.get_active_window(), nil
        mgem.switching.passing(function()
            for _, window in ipairs(hl.get_workspace_windows(WORKSPACE)) do
                if windows.in_front(window) then
                    hiding.bring_back(window)
                    if window.workspace.id == workspace.id then back = window end
                end
            end
            hl.dispatch(hl.dsp.focus({ workspace = workspace }))
        end)
        -- With all hidden there was none in use, and Hyprland may know of no last one.
        used = used or workspace.last_window or back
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
            put_away()
            if not hiding.let_go() and window and hiding.is_hidden(window) then mgem.switching.go(window.address) end
        end, { timeout = 1, type = "oneshot" })
    end)
end

return hiding
