-- SPDX-License-Identifier: GPL-3.0-or-later
--
-- The mode of each workspace: "desktop", where windows float, "strip", where they
-- stand in a row, and "grid", where they share the screen. Dialogs float in every mode, and so do the windows
-- that the person floats, see floating.lua.
--
-- The modes are kept in a file, so that they outlast a reload and a session, and so
-- that MGEM's programs can follow them.

local windows = dofile("/usr/share/mgem/hypr/windows.lua")
local floating = dofile("/usr/share/mgem/hypr/floating.lua")
local fullscreen = dofile("/usr/share/mgem/hypr/fullscreen.lua")
local places = dofile("/usr/share/mgem/hypr/places.lua")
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
-- Whether the windows of a strip can be given widths one by one, as the file last said.
local widths_set = true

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
    local text = file:read("a")
    widths_set = not text:find('"widths"%s*:%s*false')
    for name, mode in text:gmatch('"(%d+)"%s*:%s*"(%a+)"') do
        if chosen[name] and layouts[mode] then chosen[name] = mode end
    end
    file:close()
end

-- What mgem-frame lays out a strip with, without a word to any window: see Strip.hpp. It is nil where the plugin is not
-- there, or older than this file.
local function lay_strip()
    return hl.plugin and hl.plugin.mgem_frame and hl.plugin.mgem_frame.lay_strip
end

-- The modes, and whether the windows of a strip can be given widths one by one, which MGEM's programs say when they
-- cannot. Written beside the file and moved over it, so that nobody reads half of it.
local function save()
    -- "Hyprland --verify-config" runs this as well, without screens or plugins, and is to leave what was found.
    if #hl.get_monitors() > 0 then widths_set = lay_strip() ~= nil end
    local rows = {}
    for workspace = 1, last do
        rows[workspace] = string.format('    "%d": "%s"', workspace, chosen[tostring(workspace)])
    end
    local file = io.open(path .. ".new", "w")
    if not file then return end
    file:write("{\n", table.concat(rows, ",\n"), string.format(',\n    "widths": %s\n}\n', widths_set))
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

-- What decides how wide the windows of a strip are. Returns the width of each of its columns, as a `part` of a
-- `whole`. The places are those of the workspace's layout, or as many equal ones as its screen is set to show. Fewer
-- columns than places share the screen, by the parts of the first ones. More begin again with the first place, so
-- that as many as there are places fill the screen wherever the strip stands. While places are kept for the programs
-- of the layout, each column has the part of its own.
local function widths_for(name, screen, columns)
    local parts = lay_strip() and look.strip_layouts[name]
    local kept = parts and places.of(name, columns, #parts)
    if not parts then
        parts = {}
        for place = 1, count_for(screen) do parts[place] = 1 end
    end
    local whole, counted, widths = 0, {}, {}
    for column = 1, #columns do
        local place = kept and kept[column] or (column - 1) % #parts + 1
        if not counted[place] then whole = whole + parts[place] end
        counted[place] = true
        widths[column] = { part = parts[place] }
    end
    for _, width in ipairs(widths) do width.whole = whole end
    return widths
end

local function mark_of(width)
    return string.format("mgem-share_%d_%d", width.part, width.whole)
end

-- A window in a strip is tagged with the width that its column was given, so that a change of the layout, the number,
-- the screen, the windows or their order is seen also after a reload, and one that was made by hand stays. A stack has
-- the tag on all its windows. Without a width the tag goes.
local function mark(window, width)
    local wanted = width and mark_of(width)
    for _, one in ipairs(windows.together(window)) do
        for _, found in ipairs(one.tags or {}) do
            if found:match("^mgem%-share_") and found ~= wanted then windows.untag(one, found) end
        end
        if wanted then tag(one, wanted) end
    end
end

-- Returns the columns of the strip on a workspace, from left to right, each a list of its windows: of a stack the one
-- in front. There are none where there is no strip.
local function columns_of(name)
    local columns = {}
    if chosen[name] ~= "strip" then return columns end
    for _, window in ipairs(hl.get_workspace_windows(name)) do
        if not window.floating and window.layout and window.layout.column and windows.in_front(window) then
            local index = window.layout.column.index + 1
            columns[index] = columns[index] or {}
            table.insert(columns[index], window)
        end
    end
    return columns
end

-- Hyprland by itself can only make all columns alike without giving the keyboard to each, and only in the strip in use.
-- Any other waits until it comes into view.
local function lay_alike(columns, count)
    local used = hl.get_active_window()
    if not used or used.workspace.id ~= columns[1][1].workspace.id or not (used.layout and used.layout.column) then
        return false
    end
    -- "fit all" shows the strip from its start. From there a fit of one column leaves none cut.
    for _, message in ipairs({ "fit all", "colresize all %.6f", "colresize %.6f" }) do
        hl.dispatch(hl.dsp.layout(message:format(1 / count)))
    end
    return true
end

-- Gives the columns of a strip their widths, `again` also those that were made by hand since. The strip then shows
-- the window that has `come` to it, or the one that was used last there.
local function lay(name, again, come)
    local columns = columns_of(name)
    local workspace = columns[1] and columns[1][1].workspace
    -- A window that fills the screen would lose it to the others. They follow when it goes back.
    if not workspace or workspace.has_fullscreen then return end
    local widths, wrong, new = widths_for(name, workspace.monitor.name, columns), {}, {}
    for index, column in ipairs(columns) do
        for _, window in ipairs(column) do
            if again or not has_tag(window, mark_of(widths[index])) then wrong[index] = true end
        end
        if wrong[index] then new[column[1].address] = widths[index].part / widths[index].whole end
    end
    if not next(wrong) then return end

    local seen = come or workspace.last_window
    if not seen or seen.floating or not seen.layout or not seen.layout.column then
        -- That one floats. Of the others it is the one that was used last.
        seen = columns[1][1]
        for _, column in ipairs(columns) do
            for _, window in ipairs(column) do
                if window.focus_history_id < seen.focus_history_id then seen = window end
            end
        end
    end
    local place, done = seen.layout.column.index + 1, nil
    if lay_strip() then
        -- When only the one that has come gets a width, the strip stays where it is as far as it can. Else it is shown
        -- from its start, which leaves none cut.
        local alone = come and wrong[place] and next(wrong) == place and not next(wrong, place)
        done = lay_strip()(new, seen.address, alone or false)
    else
        done = lay_alike(columns, widths[1].whole)
    end
    if not done then return end
    for index in pairs(wrong) do
        for _, window in ipairs(columns[index]) do mark(window, widths[index]) end
    end
end

--- Gives new widths to the windows in strips that are to have others than they were given.
function modes.follow()
    for workspace = 1, last do
        local name = tostring(workspace)
        places.arrange(name, columns_of(name), look.strip_layouts[name], function(window) mark(window, nil) end)
        lay(name)
    end
    places.release()
end

-- Hyprland has given a window its place, or taken it out, right after it tells of it.
local waiting = false
local function soon()
    if waiting then return end
    waiting = true
    hl.timer(function()
        waiting = false
        modes.follow()
    end, { timeout = 1, type = "oneshot" })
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
    hl.window_rule(fullscreen.rule(workspace, mode ~= "desktop"))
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
        -- One that the person floats has the frame of a desktop, also where the others have no title bars.
        hl.window_rule({
            name = "frame-floated-" .. workspace,
            match = { class = "negative:^mgem-.*", workspace = workspace, float = true, tag = floating.TAG },
            ["mgem_frame:form"] = "full",
        })
        -- The others that float in a strip or a grid are dialogs, and the plugin gives them this form.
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
        hl.window_rule({
            name = "own-floated-stack-" .. workspace,
            match = { class = "^mgem-.*", workspace = workspace, float = true, group = true, tag = floating.TAG },
            ["mgem_frame:form"] = "full",
            border_size = 1,
        })
    end
end

-- Floats a window or lays it out, as the mode of its workspace asks. A stack follows as one.
local function settle(window)
    local mode = window.workspace and chosen[window.workspace.name]
    if not mode or window.pinned or has_tag(window, "mgem-small") then return end
    local float = mode == "desktop" or floating.wanted(window)
    if window.floating == float then return end
    windows.unfill(window)
    if not float then
        windows.keep_place(window)
        -- What it was before it got an exact size is over.
        for _, one in ipairs(windows.together(window)) do windows.take_before_size(one) end
        hl.dispatch(hl.dsp.window.float({ action = "disable", window = window }))
        return
    end
    local place
    for _, one in ipairs(windows.together(window)) do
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
    places.drop(name)
    save()
    set_rules(name)
    hl.dispatch(hl.dsp.event("mgem-modes")) -- for Modes.qml, which reads the file again
    for _, window in ipairs(hl.get_workspace_windows(name)) do
        settle(window)
        -- Hyprland lays them out a moment later, with the widths that they had when they opened.
        mark(window, nil)
    end
    soon()
end

-- Whether a workspace has no windows but dialogs, those of MGEM's small programs and pinned ones.
local function is_free(name)
    for _, window in ipairs(hl.get_workspace_windows(name)) do
        local small = has_tag(window, "mgem-small") or windows.has_size(window)
        if window.mapped and not window.pinned and not small then return false end
    end
    return true
end

--- Readies a workspace for the programs of a layout, if it has no windows and is not waiting for them already: it
--- becomes a strip that keeps a place for each. `wish` is as places.begin has it. Returns whether they are to be
--- started.
function modes.fill(workspace, wish)
    local name = tostring(workspace)
    local free = chosen[name] ~= nil and not places.waits(name, wish) and is_free(name)
    if free then
        mgem.stacks.let_go(name)
        modes.set("strip", name)
        places.begin(name, wish)
    end
    return free
end

--- Notes a click on the desktop, for the programs that a layout is starting. mgem-shell tells it.
modes.desktop_clicked = places.touch

--- Gives the windows in the strip on a workspace, by default the one in use, the widths of its layout again, or
--- without a layout the same width.
function modes.share(workspace)
    lay(tostring(workspace or hl.get_active_workspace().name), true)
end

--- Has the windows of a program, by their class, float in every mode from the start.
modes.always_float = floating.always

--- Floats a window in a strip or a grid, by default the one in use, or lays it out again where it stood. `on` says
--- which, by default the other of the two. On a desktop all windows float, and with false it is laid out in the next
--- strip or grid.
function modes.float(window, on)
    window = window or hl.get_active_window()
    if not floating.can_change(window) then return end
    local name, used = window.workspace.name, hl.get_active_window()
    if not chosen[name] then return end
    if chosen[name] == "desktop" then
        if on == false then floating.want(window, false) end
        return
    end
    if on == nil then on = not window.floating end
    if window.floating == on then return end
    windows.unfill(window)
    if on then
        local closed_up = floating.leaves(window)
        floating.want(window, true)
        settle(window)
        closed_up()
        -- It has come to the front, where a dialog can be that waits for an answer.
        for _, other in ipairs(hl.get_workspace_windows(name)) do
            if has_tag(other, "mgem-small") then
                hl.dispatch(hl.dsp.window.alter_zorder({ mode = "top", window = other }))
            end
        end
    else
        floating.want(window, false)
        floating.returns(window, name, function() settle(window) end)
        if used then hl.dispatch(hl.dsp.focus({ window = used })) end
    end
    mark(window, nil)
    soon()
    hl.dispatch(hl.dsp.event("mgem-window")) -- for Modes.qml, which looks again
end

--- Moves the window in use to a side, "left", "right", "up" or "down". Hyprland does not tell of that, and in a
--- layout the window gets the width of its new place.
function modes.move(side)
    hl.dispatch(hl.dsp.window.move({ direction = side }))
    soon()
end

--- Remembers the size that a window has by itself, for when it has no place on a desktop yet. MGEM's own
--- programs tell it. The window is named as Hyprland's selectors do.
function modes.keep_size(selector, width, height)
    local window = hl.get_window(selector)
    if not window then return end
    windows.keep_size(window, width, height)
    hl.dispatch(hl.dsp.event("mgem-window")) -- for Modes.qml, which looks again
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

    places.start()
    for workspace = 1, last do set_rules(tostring(workspace)) end
    if windows.framed then
        hl.window_rule({ name = "frame-own", match = { class = "^mgem-.*", group = false },
            ["mgem_frame:form"] = "none" })
    end

    -- A workspace that is moved by hand stays where it was put.
    local function stay()
        for workspace in pairs(usual) do set_rules(workspace) end
    end
    hl.on("hyprland.start", stay)
    -- The first reading can come before there is a screen.
    hl.on("hyprland.start", save)
    hl.on("workspace.move_to_monitor", function() hl.timer(stay, { timeout = 1, type = "oneshot" }) end)

    hl.on("window.open_early", function(window)
        local numbered = window.workspace and chosen[window.workspace.name]
        if numbered and not has_tag(window, "mgem-laid-out") then
            tag(window, "mgem-small")
        elseif numbered and floating.opens(window) then
            floating.want(window, true)
        end
        places.open_early(window)
    end)
    hl.on("window.open", windows.show_title)

    -- A screen with a number of its own has a width for new windows of its own.
    for screen, count in pairs(look.strip_screens) do
        hl.window_rule({ name = "strip-" .. screen, match = { workspace = "m[" .. screen .. "]" },
            scrolling_width = 1 / count })
    end
    hl.on("window.open", function(window)
        -- It can have come to a stack that floats.
        local members = windows.together(window)
        local other = members[1] == window and members[2] or members[1]
        if other and floating.follow(window, other) then hl.dispatch(hl.dsp.event("mgem-window")) end
        if window.workspace and chosen[window.workspace.name] == "strip" and not window.floating then
            -- The width that it opens with.
            mark(window, { part = 1, whole = count_for(window.monitor.name) })
        end
        places.open(window)
        soon()
    end)
    hl.on("window.active", places.use)
    hl.on("workspace.active", places.arrive)
    hl.on("window.close", soon)
    -- One was floated or laid out again, by a key or by dragging it to another place.
    hl.on("window.update_state", soon)
    -- Without the plugin a strip can have waited for this.
    hl.on("workspace.active", function() if not lay_strip() then soon() end end)
    -- The number or the layout may have changed with the reload that runs this, and a screen that comes or goes takes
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
        soon()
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
            places.leave(window)
            settle(window)
            -- It has the width that it opened with, which may be another screen's.
            mark(window, nil)
            if window.workspace and windows.in_front(window) then lay(window.workspace.name, false, window) end
            modes.follow()
        end, { timeout = 1, type = "oneshot" })
    end)
end

return modes
