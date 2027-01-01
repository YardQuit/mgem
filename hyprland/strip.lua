-- SPDX-License-Identifier: GPL-3.0-or-later
--
-- How the windows of a strip stand: the width of each column and the heights of the windows in it, by the layout that
-- the workspace has, or by the number of windows that its screen is set to show. rows.lua says which windows stand
-- above each other, and places.lua does so while a layout starts its programs. modes.lua says which workspaces are
-- strips, and when something has changed.
--
-- A layout has `widths`, a part of the screen for each place side by side, and `rows`, the heights from top to bottom
-- in those places that have several windows above each other, by their numbers.

local windows = dofile("/usr/share/mgem/hypr/windows.lua")
local rows = dofile("/usr/share/mgem/hypr/rows.lua")

local strip = {}

--- What rows.lua has, for others that move windows.
strip.rows = rows

-- The look, the module places, and a function that says whether a workspace is a strip, by its name.
local look, places, is_strip = nil, nil, nil

-- Returns what mgem-frame lays out a strip with, without a word to any window: see Strip.hpp. It is nil where the
-- plugin is not there, or is older than this file.
local function arrange_strip()
    return hl.plugin and hl.plugin.mgem_frame and hl.plugin.mgem_frame.arrange_strip
end

-- Returns the same of the mgem-frame before that, which goes on until the next login after an update. It only gives
-- widths.
local function lay_strip()
    return hl.plugin and hl.plugin.mgem_frame and hl.plugin.mgem_frame.lay_strip
end

--- Whether the windows of a strip can be put above each other, which takes mgem-frame.
function strip.sets_rows()
    return arrange_strip() ~= nil
end

--- Whether the windows of a strip can be given widths one by one, which takes mgem-frame too.
function strip.sets_widths()
    return arrange_strip() ~= nil or lay_strip() ~= nil
end

--- Returns how many windows stand side by side in a strip on the screen with this name.
function strip.count_for(screen)
    return look.strip_screens[screen] or look.strip_windows
end

-- Returns the layout that a workspace has, or nil.
local function layout_of(name)
    local widths = strip.sets_widths() and look.strip_layouts[name]
    return widths and { widths = widths, rows = strip.sets_rows() and look.strip_rows[name] or {} } or nil
end

-- Returns a layout with as many equal places as there are to be side by side.
local function equal(count)
    local widths = {}
    for place = 1, count do widths[place] = 1 end
    return { widths = widths, rows = {} }
end

--- Returns a layout with its programs, as places.begin has it, in the form that can be laid out: without a new enough
--- mgem-frame no windows stand above each other. The programs of those that would are then without a place. Those of a
--- stack come together all the same.
function strip.possible(wish)
    if strip.sets_rows() then return wish end
    local place, more, programs, stacks = 0, #wish.widths, {}, {}
    for column = 1, #wish.widths do
        for row = 1, wish.rows[column] and #wish.rows[column] or 1 do
            place = place + 1
            if row > 1 then more = more + 1 end
            local next_place = row == 1 and column or more
            programs[next_place], stacks[next_place] = wish.programs[place], wish.stacks[place]
        end
    end
    return { widths = wish.widths, rows = {}, programs = programs, stacks = stacks }
end

-- What decides how wide the windows of a strip are, and how high. Returns for each of its columns its `width`, and its
-- `heights` where it stands in a place with several windows, each as a `part` of a `whole`. Fewer columns than places
-- share the screen, by the parts of the first ones. More begin again with the first place, so that as many as there
-- are places fill the screen wherever the strip stands. In a column it is the same with fewer windows. One with more
-- than its place has keeps its heights. While places are kept for the programs of the layout, each column says itself
-- which one it is.
local function shares_for(layout, columns)
    local whole, counted, shares = 0, {}, {}
    for index, column in ipairs(columns) do
        local place = column.column or (index - 1) % #layout.widths + 1
        if not counted[place] then whole = whole + layout.widths[place] end
        counted[place] = true
        shares[index] = { width = { part = layout.widths[place] } }
        local parts = layout.rows[place]
        if parts and #column <= #parts then
            local height, heights = 0, {}
            for row = 1, #column do
                heights[row] = { part = parts[column.rows and column.rows[row] or row] }
                height = height + heights[row].part
            end
            for _, share in ipairs(heights) do share.whole = height end
            shares[index].heights = heights
        end
    end
    for _, share in ipairs(shares) do share.width.whole = whole end
    return shares
end

-- The tag for a share: of the screen, "share", or of the height of a column, "part".
local function mark_of(kind, share)
    return share and string.format("mgem-%s_%d_%d", kind, share.part, share.whole)
end

local function mark_as(kind, window, share)
    local wanted = mark_of(kind, share)
    for _, one in ipairs(windows.together(window)) do
        for _, found in ipairs(one.tags or {}) do
            if found:match("^mgem%-" .. kind .. "_") and found ~= wanted then windows.untag(one, found) end
        end
        if wanted and not windows.has_tag(one, wanted) then windows.tag(one, wanted) end
    end
end

--- Tags a window in a strip with the width that its column was given and the height that it was given there, so that a
--- change of the layout, the number, the screen, the windows or their order is seen also after a reload, and what was
--- made by hand stays. A stack has the tags on all its windows. Without a width or a height that tag goes.
function strip.mark(window, width, height)
    mark_as("share", window, width)
    mark_as("part", window, height)
end

-- Returns the columns of the strip on a workspace, from left to right, each a list of its windows from top to bottom:
-- of a stack the one in front.
local function columns_of(name)
    local columns, places_there = {}, {}
    for _, window in ipairs(hl.get_workspace_windows(name)) do
        local layout = not window.floating and windows.in_front(window) and window.layout
        if layout and layout.column then
            local index = layout.column.index + 1
            columns[index], places_there[index] = columns[index] or {}, places_there[index] or {}
            -- They come in no order, and one that is just closing may be missing.
            local row = 1
            while places_there[index][row] and places_there[index][row] < layout.index_in_column do row = row + 1 end
            table.insert(columns[index], row, window)
            table.insert(places_there[index], row, layout.index_in_column)
        end
    end
    return columns
end

-- Whether two lists of columns have the same windows in the same places.
local function same(one, other)
    if #one ~= #other then return false end
    for index, column in ipairs(one) do
        if #column ~= #other[index] then return false end
        for row, window in ipairs(column) do
            if window ~= other[index][row] then return false end
        end
    end
    return true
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

-- Brings columns in the order of `wish` where only Hyprland can do it, which changes one with another.
local function swap(columns, wish)
    local fronts = {}
    for index, column in ipairs(columns) do fronts[index] = column[1] end
    for index, column in ipairs(wish) do
        for at = index + 1, #fronts do
            if fronts[at] == column[1] then
                hl.dispatch(hl.dsp.window.swap({ target = fronts[index], window = fronts[at] }))
                -- Widths stay with the places.
                strip.mark(fronts[index])
                strip.mark(fronts[at])
                fronts[index], fronts[at] = fronts[at], fronts[index]
            end
        end
    end
end

-- Returns the window that a strip is to show: the one that has `come` to it, or else the one that was used last there.
local function shown(columns, come)
    local seen = come or columns[1][1].workspace.last_window
    if seen and not seen.floating and seen.layout and seen.layout.column then return seen end
    -- That one floats.
    seen = columns[1][1]
    for _, column in ipairs(columns) do
        for _, window in ipairs(column) do
            if window.focus_history_id < seen.focus_history_id then seen = window end
        end
    end
    return seen
end

-- Lays out a strip as `wish` has it, where the columns in `wrong` get their width and their heights. Those that change
-- but have no heights in the layout get equal ones. Returns whether that was done.
local function lay(columns, wish, shares, wrong, seen, stay)
    if not strip.sets_rows() then
        swap(columns, wish)
        if not lay_strip() then return lay_alike(wish, shares[1].width.whole) end
        local widths = {}
        for index in pairs(wrong) do
            widths[wish[index][1].address] = shares[index].width.part / shares[index].width.whole
        end
        return lay_strip()(widths, seen.address, stay)
    end
    local stood, list = {}, {}
    for _, column in ipairs(columns) do
        for _, window in ipairs(column) do stood[window.address] = column end
    end
    for index, column in ipairs(wish) do
        local share, own = shares[index], wrong[index] or {}
        local changed = not same({ column }, { stood[column[1].address] })
        list[index] = { width = own.width and share.width.part / share.width.whole or nil }
        for row, window in ipairs(column) do
            local height = share.heights and share.heights[row]
            list[index][row] = { window.address, own.heights and height and height.part / height.whole
                or changed and not height and 1 / #column or nil }
        end
    end
    return arrange_strip()(list, seen.address, stay)
end

-- Returns for how many windows above each other each place of a layout has room.
local function room_of(layout)
    local room = {}
    for place = 1, #layout.widths do room[place] = layout.rows[place] and #layout.rows[place] or 1 end
    return room
end

-- Whether a window has the screen of a workspace. While another opens below it, Hyprland says so only of the window.
local function is_filled(workspace)
    if workspace.has_fullscreen then return true end
    for _, window in ipairs(hl.get_workspace_windows(workspace.name)) do
        if (window.fullscreen or 0) > 0 then return true end
    end
    return false
end

--- Notes how the windows of a strip stand just now. To be called before one of them goes: Hyprland does not tell when a
--- message of its own has moved some.
function strip.note(name)
    local workspace = is_strip(name) and hl.get_workspace(name)
    if not workspace or is_filled(workspace) or not strip.sets_rows() then return end
    local layout = layout_of(name) or equal(strip.count_for(workspace.monitor.name))
    local _, picture = rows.wish(name, columns_of(name), room_of(layout), true)
    rows.keep(name, picture)
end

--- Lays out the strip on a workspace, if it is one: its windows come to the rows and columns where they belong, and get
--- the widths and heights that they are to have, with `again` also those that were changed by hand since. The strip
--- then shows the window that has `come` to it, or the one that was used last there.
function strip.follow(name, again, come)
    local workspace = is_strip(name) and hl.get_workspace(name)
    -- A window that fills the screen would lose it to the others. They follow when it goes back.
    if not workspace or is_filled(workspace) then return end
    local columns, layout = columns_of(name), layout_of(name)
    local back, belong = {}, false
    if strip.sets_rows() then back, belong = rows.back(name, columns) end
    -- Hyprland has given them a width and a height of its own.
    for _, window in ipairs(back) do strip.mark(window) end
    local wish = places.arrange(name, columns, layout, belong)
    layout = layout or equal(strip.count_for(workspace.monitor.name))
    local picture
    if strip.sets_rows() then
        local stand
        stand, picture = rows.wish(name, wish or columns, room_of(layout), wish ~= nil)
        wish = wish or stand
    end
    wish = wish or columns
    if #wish == 0 then return picture and rows.keep(name, picture) end

    local shares, wrong = shares_for(layout, wish), {}
    local function is_wrong(index, what)
        wrong[index] = wrong[index] or {}
        wrong[index][what] = true
    end
    for index, column in ipairs(wish) do
        for row, window in ipairs(column) do
            local height = shares[index].heights and shares[index].heights[row]
            if again or not windows.has_tag(window, mark_of("share", shares[index].width)) then
                is_wrong(index, "width")
            end
            if height and (again or not windows.has_tag(window, mark_of("part", height))) then
                is_wrong(index, "heights")
            end
        end
    end
    if next(wrong) or not same(wish, columns) then
        -- When only the column that a window has come to gets anything, the strip stays where it is as far as it can.
        -- Else it is shown from its start, which leaves none cut.
        local alone = come ~= nil and next(wrong) ~= nil
        for index in pairs(wrong) do
            local own = false
            for _, window in ipairs(wish[index]) do own = own or window == come end
            alone = alone and own
        end
        if not lay(columns, wish, shares, wrong, shown(columns, come), alone) then return end
    end
    for index, column in ipairs(wish) do
        for row, window in ipairs(column) do
            strip.mark(window, shares[index].width, shares[index].heights and shares[index].heights[row])
        end
    end
    if picture then rows.keep(name, picture) end
end

--- Takes the look, the module places, and a function that says of a workspace, by its name, whether it is a strip.
function strip.start(values, kept_places, test)
    look, places, is_strip = values, kept_places, test
    rows.start()
end

return strip
