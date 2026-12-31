-- SPDX-License-Identifier: GPL-3.0-or-later
--
-- Full screen, the whole screen or within the window's frame. Hyprland keeps two things of a window: whether it fills
-- the screen, `fullscreen`, and what its program was told, `fullscreen_client`, each 0 for neither, 1 for full size and
-- 2 for full screen. A program that has been told of a full screen drops its toolbars and fills whatever its window is.
--
-- In a strip and a grid only that second one follows when a program asks by itself, so its window keeps its place. On a
-- desktop both follow. The keys give either in every mode.

local windows = dofile("/usr/share/mgem/hypr/windows.lua")

local fullscreen = {}

local WHOLE, WITHIN = 2, 0

-- Has the menu bar look again.
local function tell() hl.dispatch(hl.dsp.event("mgem-window")) end

-- For FullScreenHint.qml: a window was given the whole screen by the key, and one does not have it any longer.
local function tell_whole() hl.dispatch(hl.dsp.event("mgem-whole")) end
local function tell_over() hl.dispatch(hl.dsp.event("mgem-whole-over")) end

-- Returns what mgem-frame has for the wishes of programs, or nil where it is not there, or is from before that until
-- the next login.
local function requests()
    local frame = hl.plugin and hl.plugin.mgem_frame
    return frame and frame.left_fullscreen and frame
end

--- Returns the rule that keeps programs on a workspace within their frames, or with `on` false lets them have the
--- screen. There a window also stays on its workspace when its program names the screen that it wants.
function fullscreen.rule(workspace, on)
    return { name = "fullscreen-" .. workspace, match = { workspace = workspace }, enabled = on,
        sync_fullscreen = false, ["mgem_frame:stays"] = requests() and true or nil }
end

--- Gives the window in use the whole screen, or puts it back to what it was before that.
function fullscreen.whole()
    local window = hl.get_active_window()
    if not window then return end
    if window.fullscreen == WHOLE then
        local before = windows.take_before_whole(window) or { internal = 0, client = 0 }
        windows.fill(window, before.internal, before.client)
        windows.bring_back(window)
    elseif not window.pinned then
        -- Hyprland does not give a pinned one the screen, but would tell its program so.
        if window.workspace then mgem.note(window.workspace.name) end
        windows.keep_before_whole(window)
        windows.fill(window, WHOLE, 2)
        tell_whole()
    end
    tell()
end

--- Tells the program in use that it has the whole screen, while its window stays as it is, or no longer. One that has
--- the screen goes back into its frame.
function fullscreen.within()
    local window = hl.get_active_window()
    if not window then return end
    if window.fullscreen == WHOLE then
        windows.take_before_whole(window)
        windows.fill(window, WITHIN, 2)
        windows.bring_back(window)
    else
        windows.fill(window, window.fullscreen, window.fullscreen_client == 2 and window.fullscreen or 2)
    end
    tell()
end

-- What was last seen of each window, by its address: the two, and where it stood.
local seen = {}
local unseen = { internal = 0, client = 0 }

local function look_at(window)
    return { internal = window.fullscreen, client = window.fullscreen_client, floating = window.floating,
        workspace = window.workspace and window.workspace.id, stacked = window.group ~= nil,
        in_strip = window.layout ~= nil and window.layout.column ~= nil }
end

local function same(one, other)
    for key, value in pairs(one) do
        if other[key] ~= value then return false end
    end
    return true
end

-- Returns what `now` is to be for a window that was as `before`, as two numbers.
local function wanted(before, now)
    local stands = now.floating == before.floating and now.workspace == before.workspace
        and now.stacked == before.stacked and now.in_strip == before.in_strip
    local internal, client = now.internal, now.client
    if client == 2 then
        -- Full size is kept while its program goes to full screen within the frame.
        if before.internal == 1 and before.client < 2 and internal == 0 then internal = 1 end
        return internal, client
    end
    if before.client == 2 and before.internal < WHOLE and not stands and before ~= unseen then
        -- With its new place Hyprland has forgotten what the program was told, and the program still believes it.
        return internal, 2
    end
    if before.client == 2 and before.internal == 1 and internal == 1 then return 1, 1 end
    -- Hyprland tells every program that it has full size, and Chromium asks to have that back as it leaves. For one
    -- that asks later see `follow`.
    if before.client == 2 and not before.large and client == 1 then return 0, 0 end
    -- Otherwise the one that has changed leads.
    if client ~= before.client then return client, client end
    return internal, internal
end

-- Brings the two into line after one of them has changed. Where they do not follow each other by themselves, full size
-- still goes for both, and a program that leaves the full screen gives the screen back.
local function follow(window)
    local address = window.address
    local before, now = seen[address] or unseen, look_at(window)
    if same(now, before) then return end
    local internal, client = wanted(before, now)
    if internal ~= now.internal or client ~= now.client then
        windows.fill(window, internal, client)
    elseif client ~= before.client or internal ~= before.internal then
        windows.hold_fullscreen(window)
    end
    if internal ~= WHOLE then windows.take_before_whole(window) end
    -- As Hyprland does by itself after the whole screen, for windows that are laid out.
    if before.client == 2 and before.internal < WHOLE and now.client == 0 and client == 0 and not now.floating
        and requests() then
        requests().left_fullscreen(window.address)
    end
    now.internal, now.client = internal, client
    -- Whether it has full size, or had it before it got the whole screen.
    if internal == WHOLE then now.large = before.large or before.internal == 1 else now.large = internal == 1 end
    seen[address] = now
    if before.internal == WHOLE and internal ~= WHOLE then tell_over() end
    tell()
end

--- Begins to look after the windows. `look` is as in mgem.lua.
function fullscreen.start(look)
    windows.start(look)
    -- A game is to have the screen. Not every one can be told: these are those of Steam, and what says so itself.
    for name, match in pairs({ steam = { class = "^(steam_app_.*|gamescope)$" }, content = { content = "game" } }) do
        hl.window_rule({ name = "fullscreen-game-" .. name, match = match, sync_fullscreen = true,
            ["mgem_frame:stays"] = requests() and false })
    end
    hl.on("window.update_rules", function(window)
        if same(look_at(window), seen[window.address] or unseen) then return end
        -- Hyprland is in the middle of the change.
        hl.timer(function() if window.mapped then follow(window) end end, { timeout = 1, type = "oneshot" })
    end)
    hl.on("window.close", function(window)
        if (seen[window.address] or unseen).internal == WHOLE then tell_over() end
        seen[window.address] = nil
    end)
end

return fullscreen
