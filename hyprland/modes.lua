-- SPDX-License-Identifier: GPL-3.0-or-later
--
-- The mode of each workspace: "desktop", where windows float, "strip", where they
-- stand in a row, and "grid", where they share the screen. Small windows, such as
-- dialogs and accessories, float in every mode.
--
-- The modes are kept in a file, so that they outlast a reload and a session, and so
-- that MGEM's programs can follow them.

local windows = dofile("/usr/share/mgem/hypr/windows.lua")
local has_tag, tag = windows.has_tag, windows.tag

local modes = {}

-- The numbered workspaces have a mode of their own. Any other is a grid.
local last = 9
local usual = { ["1"] = "desktop", ["2"] = "strip", ["3"] = "grid" }

-- Nothing is laid out on a desktop, but Hyprland gives a new window the size its
-- layout expects, before it knows that the window floats. "scrolling" expects none,
-- so the window opens at its own size.
local layouts = { desktop = "scrolling", strip = "scrolling", grid = "dwindle" }

local chosen, path, look = {}, nil, nil

-- How much of the frame mgem-frame draws in each mode, as WindowMode.qml has it for MGEM's
-- own windows.
local forms = { desktop = "full", strip = "slim", grid = "thin" }

local function load()
    for workspace = 1, last do
        local name = tostring(workspace)
        chosen[name] = usual[name] or "desktop"
    end
    local file = io.open(path, "r")
    if not file then return end
    for name, mode in file:read("a"):gmatch('"(%d+)"%s*:%s*"(%a+)"') do
        if chosen[name] and layouts[mode] then chosen[name] = mode end
    end
    file:close()
end

-- Written beside the file and moved over it, so that nobody reads half of it.
local function save()
    local rows = {}
    for workspace = 1, last do
        rows[workspace] = string.format('    "%d": "%s"', workspace, chosen[tostring(workspace)])
    end
    local file = io.open(path .. ".new", "w")
    if not file then return end
    file:write("{\n", table.concat(rows, ",\n"), "\n}\n")
    file:close()
    os.rename(path .. ".new", path)
end

-- Returns the name of the screen that a workspace is on, if there is one.
local function screen_of(workspace)
    local found = hl.get_workspace(workspace)
    local screen = found and found.monitor
    return screen and screen.name ~= "FALLBACK" and screen.name or nil
end

-- How many windows stand side by side in a strip on the screen with this name.
local function count_for(screen)
    return look.strip_screens[screen] or look.strip_windows
end

-- A tiled window in a strip is tagged with how many its width was made for, so that a change of
-- the number, the screen or the windows is seen also after a reload. A stack has it on all its windows.
local function mark(window, count)
    local wanted = "mgem-share_" .. count
    for _, one in ipairs(window.group and window.group.members or { window }) do
        for _, found in ipairs(one.tags or {}) do
            if found:match("^mgem%-share_") and found ~= wanted then windows.untag(one, found) end
        end
        tag(one, wanted)
    end
end

-- Returns the windows that stand in the strip of a workspace, if it is one: of a stack the one in front.
local function strip_of(name)
    local found = {}
    if chosen[name] ~= "strip" then return found end
    for _, window in ipairs(hl.get_workspace_windows(name)) do
        if not window.floating and window.layout and window.layout.column and windows.in_front(window) then
            found[#found + 1] = window
        end
    end
    return found
end

-- Runs layout messages on the strip that a window is in. Hyprland takes them only for the
-- workspace and window in use, so the keyboard goes there and back before anything is drawn.
local function tell_strip(window, messages)
    local used, monitor = hl.get_active_window(), hl.get_active_monitor()
    local workspace = window.workspace
    local shown = workspace.monitor.active_workspace
    hl.dispatch(hl.dsp.focus({ window = window }))
    for _, message in ipairs(messages) do hl.dispatch(hl.dsp.layout(message)) end
    if shown and shown.id ~= workspace.id then hl.dispatch(hl.dsp.focus({ workspace = shown.id })) end
    if monitor and monitor.name ~= workspace.monitor.name then
        hl.dispatch(hl.dsp.focus({ monitor = monitor.name }))
    end
    if used then hl.dispatch(hl.dsp.focus({ window = used })) end
end

-- The width of one column of `count`, as a layout message takes it.
local function part(count)
    return string.format("colresize %.6f", 1 / count)
end

-- How many columns the windows of a strip make, and how many of them are to be seen whole: all of
-- them, or the screen's number when there are more.
local function columns_of(strip)
    local columns, count = {}, 0
    for _, window in ipairs(strip) do
        local index = window.layout.column.index
        if not columns[index] then columns[index], count = true, count + 1 end
    end
    return count, math.min(count, count_for(strip[1].monitor.name))
end

-- Gives the windows of a strip the same width, so that as many as are to be seen whole fill the screen.
local function equalize(name)
    local strip = strip_of(name)
    if #strip == 0 then return end
    local count, shown = columns_of(strip)
    local seen = strip[1].workspace.last_window
    if not seen or seen.floating then seen = strip[1] end
    -- "fit all" shows the strip from its start. From there a fit of one column leaves none cut.
    local messages = { "fit all" }
    if count > shown then
        local width = part(shown)
        messages = { "fit all", (width:gsub("colresize", "colresize all")), width }
    end
    tell_strip(seen, messages)
    for _, window in ipairs(strip) do mark(window, shown) end
end

--- Gives new widths to every strip where as many windows are no longer to be seen as its widths were made for.
function modes.follow()
    for workspace = 1, last do
        local name = tostring(workspace)
        local strip = strip_of(name)
        local shown = #strip > 0 and select(2, columns_of(strip))
        for _, window in ipairs(strip) do
            if not has_tag(window, "mgem-share_" .. shown) then
                equalize(name)
                break
            end
        end
    end
end

-- Gives Hyprland its rules for a workspace. A rule with the same name is replaced.
local function set_rules(workspace)
    local mode = chosen[workspace]
    local clean = (mode == "strip" and not look.strip_titles) or (mode == "grid" and not look.grid_titles)
    -- Windows that meet have square corners, and would cast their shadows on each other.
    local meet = mode ~= "desktop" and look.gap == 0
    -- A strip has the inner gap at both sides of a column, the outermost ones too, so the outer gap
    -- is less there. What is left of it is the gap at the edge of the screen.
    local side = mode == "strip" and look.gap - math.floor(look.gap / 2) or look.gap
    hl.workspace_rule({
        workspace = workspace,
        gaps_out = { top = look.gap, right = side, bottom = look.gap, left = side },
        layout = layouts[mode],
        default = workspace == "1",
        persistent = usual[workspace] ~= nil,
        -- Without a screen, Hyprland takes one that is kept to the screen in use whenever screens change.
        monitor = usual[workspace] and screen_of(workspace),
        no_rounding = meet,
        no_shadow = meet,
    })
    -- While a window opens, this tag tells one that would be laid out from one that
    -- floats by itself. Without the workspace the rule comes too early to know.
    hl.window_rule({
        name = "laid-out-" .. workspace,
        match = { workspace = workspace, float = false },
        tag = "+mgem-laid-out",
    })
    hl.window_rule({
        name = "float-" .. workspace,
        match = { workspace = workspace },
        enabled = mode == "desktop",
        float = true,
    })
    -- The line is as wide without focus, so that nothing moves when the focus does. One that is not
    -- to be seen has two digits more, which let everything through.
    hl.window_rule({
        name = "clean-" .. workspace,
        match = { workspace = workspace, float = false },
        enabled = clean,
        border_size = look.active_frame and look.frame_width or 1,
        border_color = look.active_frame and string.format("rgb(%s) %s(%s)", look.frame,
            #look.other_frames == 8 and "rgba" or "rgb", look.other_frames)
            or string.format("rgb(%s)", look.ink),
    })
    if windows.framed then
        -- When a window changes one thing, such as its workspace, Hyprland applies only the
        -- rules that ask for it. So each of these fits the right windows by itself.
        hl.window_rule({
            name = "frame-" .. workspace,
            match = { class = "negative:^mgem-.*", workspace = workspace, float = mode == "desktop" },
            ["mgem_frame:form"] = clean and "none" or forms[mode],
        })
        -- In a strip or a grid only small windows float, and the plugin gives them this form.
        hl.window_rule({
            name = "frame-small-" .. workspace,
            match = { class = "negative:^mgem-.*", workspace = workspace, float = true, tag = "mgem-small" },
            ["mgem_frame:form"] = "accessory",
        })
        -- MGEM's own windows leave their frame to the plugin while they are in a stack.
        hl.window_rule({
            name = "own-stack-" .. workspace,
            match = { class = "^mgem-.*", workspace = workspace, float = mode == "desktop", group = true },
            ["mgem_frame:form"] = clean and "none" or forms[mode],
            border_size = not clean and 1 or nil,
        })
    end
end

-- Floats a window or lays it out, as the mode of its workspace asks. A stack follows as one.
local function settle(window)
    local mode = window.workspace and chosen[window.workspace.name]
    if not mode or window.pinned or has_tag(window, "mgem-small") then return end
    local float = mode == "desktop"
    if window.floating == float then return end
    windows.unfill(window)
    if not float then
        windows.keep_place(window)
        hl.dispatch(hl.dsp.window.float({ action = "disable", window = window }))
        return
    end
    local place
    for _, one in ipairs(window.group and window.group.members or { window }) do
        place = windows.take_place(one) or place
    end
    place = place or windows.new_place(window)
    hl.dispatch(hl.dsp.window.float({ action = "enable", window = window }))
    windows.put(window, place)
    -- The screen that it had this place on may be gone.
    windows.bring_back(window)
end

--- Returns the mode of a workspace, by default the one in use.
function modes.of(workspace)
    return chosen[tostring(workspace or hl.get_active_workspace().name)] or "grid"
end

--- Gives a workspace, by default the one in use, another mode. Its windows follow.
function modes.set(mode, workspace)
    local name = tostring(workspace or hl.get_active_workspace().name)
    if not layouts[mode] or not chosen[name] or chosen[name] == mode then return end
    chosen[name] = mode
    save()
    set_rules(name)
    hl.dispatch(hl.dsp.event("mgem-modes")) -- for Modes.qml, which reads the file again
    for _, window in ipairs(hl.get_workspace_windows(name)) do settle(window) end
    -- Hyprland lays them out with the widths that they had when they opened.
    equalize(name)
end

--- Gives the windows on the strip in use the same width again.
function modes.share()
    equalize(hl.get_active_workspace().name)
end

--- Goes from Desktop to Strip, to Grid and back to Desktop.
function modes.next()
    modes.set(({ desktop = "strip", strip = "grid", grid = "desktop" })[modes.of()])
end

--- Reads the modes from a file and has Hyprland follow them. `values` is the look,
--- as in mgem.lua.
function modes.start(file, values)
    path, look = file, values
    windows.start(values)
    load()
    save()

    for workspace = 1, last do set_rules(tostring(workspace)) end
    if windows.framed then
        hl.window_rule({ name = "frame-own", match = { class = "^mgem-.*", group = false }, ["mgem_frame:form"] = "none" })
    end

    -- A workspace that is moved by hand stays where it was put.
    local function stay()
        for workspace in pairs(usual) do set_rules(workspace) end
    end
    hl.on("hyprland.start", stay)
    hl.on("workspace.move_to_monitor", function() hl.timer(stay, { timeout = 1, type = "oneshot" }) end)

    hl.on("window.open_early", function(window)
        local numbered = window.workspace and chosen[window.workspace.name]
        if numbered and not has_tag(window, "mgem-laid-out") then tag(window, "mgem-small") end
    end)
    hl.on("window.open", windows.show_title)

    -- A screen with a number of its own has a width for new windows of its own.
    for screen, count in pairs(look.strip_screens) do
        hl.window_rule({ name = "strip-" .. screen, match = { workspace = "m[" .. screen .. "]" },
            scrolling_width = 1 / count })
    end
    -- While there are no more windows than the number, they share the screen, so each that comes or goes counts.
    -- Hyprland has given a window its place, or taken it out, right after the event.
    local function soon() hl.timer(modes.follow, { timeout = 1, type = "oneshot" }) end
    hl.on("window.open", function(window)
        if window.workspace and chosen[window.workspace.name] == "strip" and not window.floating then
            mark(window, count_for(window.monitor.name))
        end
        soon()
    end)
    hl.on("window.close", soon)
    -- The number may have changed with the reload that runs this, and a screen that comes or goes takes
    -- workspaces with it. Hyprland has done with either a moment later.
    local function later()
        hl.timer(function()
            modes.follow()
            -- A stack is moved along once for each window in it, which can take it far off.
            for _, window in ipairs(hl.get_windows()) do
                if window.group and windows.in_front(window) then windows.bring_back(window) end
            end
        end, { timeout = 200, type = "oneshot" })
    end
    -- One that filled its screen goes back to its place only now.
    hl.on("window.fullscreen", function(window)
        hl.timer(function() if window.mapped and window.group then windows.bring_back(window) end end,
            { timeout = 1, type = "oneshot" })
    end)
    -- "Hyprland --verify-config" says this too and crashes on a timer. It has no windows.
    hl.on("config.reloaded", function() if #hl.get_windows() > 0 then later() end end)
    hl.on("monitor.added", later)
    hl.on("monitor.removed", later)
    hl.on("monitor.layout_changed", later)
    hl.on("workspace.move_to_monitor", later)
    -- Hyprland gives the window a place of its own right after this event.
    hl.on("window.move_to_workspace", function(window)
        hl.timer(function()
            settle(window)
            -- In a strip it has the width that it opened with, which may be another screen's.
            local workspace = window.workspace
            if workspace and chosen[workspace.name] == "strip" and not window.floating and windows.in_front(window) then
                local count = count_for(window.monitor.name)
                tell_strip(window, { part(count) })
                mark(window, count)
            end
            modes.follow()
        end, { timeout = 1, type = "oneshot" })
    end)
end

return modes
