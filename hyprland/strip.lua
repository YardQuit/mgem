-- SPDX-License-Identifier: GPL-3.0-or-later
--
-- How the windows of a strip stand: the width of each column, by the layout that the workspace has, or by the number of
-- windows that its screen is set to show. modes.lua says which workspaces are strips, and when something has changed.

local windows = dofile("/usr/share/mgem/hypr/windows.lua")
local has_tag, tag = windows.has_tag, windows.tag

local strip = {}

-- The look, the module places, and a function that says whether a workspace is a strip, by its name.
local look, places, is_strip = nil, nil, nil

-- What mgem-frame lays out a strip with, without a word to any window: see Strip.hpp. It is nil where the plugin is not
-- there, or older than this file.
local function lay_strip()
    return hl.plugin and hl.plugin.mgem_frame and hl.plugin.mgem_frame.lay_strip
end

--- Returns how many windows stand side by side in a strip on the screen with this name.
function strip.count_for(screen)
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
        for place = 1, strip.count_for(screen) do parts[place] = 1 end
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

--- Tags a window in a strip with the width that its column was given, so that a change of the layout, the number,
--- the screen, the windows or their order is seen also after a reload, and one that was made by hand stays. A stack has
--- the tag on all its windows. Without a width the tag goes.
function strip.mark(window, width)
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
    if not is_strip(name) then return columns end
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

--- Gives the columns of a strip their widths, `again` also those that were made by hand since. The strip then shows
--- the window that has `come` to it, or the one that was used last there.
function strip.lay(name, again, come)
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
        for _, window in ipairs(columns[index]) do strip.mark(window, widths[index]) end
    end
end

--- Gives new widths to the windows in the strip on a workspace that are to have others than they were given.
function strip.follow(name)
    places.arrange(name, columns_of(name), look.strip_layouts[name], function(window) strip.mark(window, nil) end)
    strip.lay(name)
end

--- Whether the windows of a strip can be given widths one by one, which takes mgem-frame.
function strip.sets_widths()
    return lay_strip() ~= nil
end

--- Takes the look, the module places, and a function that says of a workspace, by its name, whether it is a strip.
function strip.start(values, kept_places, test)
    look, places, is_strip = values, kept_places, test
end

return strip
