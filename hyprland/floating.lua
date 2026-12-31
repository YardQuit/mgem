-- SPDX-License-Identifier: GPL-3.0-or-later
--
-- Windows that float in a strip or a grid because the person wants it, while the others there are laid out. Such a
-- window has a tag, which stays with it through a change of mode, to another workspace and when this is read again.
-- A dialog floats by itself and has the tag "mgem-small" instead.

local windows = dofile("/usr/share/mgem/hypr/windows.lua")

local floating = {}

--- The tag, for the rules about frames.
floating.TAG = "mgem-floated"

--- Whether a window is to float in every mode.
function floating.wanted(window)
    return windows.has_tag(window, floating.TAG)
end

--- Whether the person can choose that a window floats. Dialogs and pinned windows float in any case.
function floating.can_change(window)
    return window and window.mapped and not window.pinned and not windows.has_tag(window, "mgem-small")
end

-- The tag of a window whose program opens floating in every mode.
local ALWAYS = "mgem-floats"

--- Has the windows of a program, by their class, open floating in every mode, in the middle of the screen in use and
--- outside the stack that is in use. The person can lay each out like any other. Its dialogs stay dialogs.
function floating.always(class)
    hl.window_rule({
        name = "floats-" .. class,
        match = { class = "^" .. class:gsub("%p", "\\%0") .. "$" },
        float = true,
        tag = "+" .. ALWAYS,
        group = "barred",
    })
end

--- Whether a window that opens, and would be laid out, is to float for that.
function floating.opens(window)
    return windows.has_tag(window, ALWAYS)
end

local function set(window, on)
    if on then windows.tag(window, floating.TAG) else windows.untag(window, floating.TAG) end
end

--- Notes that a window is to float in every mode, or no longer, and all of its stack with it.
function floating.want(window, on)
    for _, one in ipairs(windows.together(window)) do set(one, on) end
end

--- Has a window that has come to a stack float as another in it does. Returns whether that is a change.
function floating.follow(window, other)
    if floating.wanted(window) == floating.wanted(other) then return false end
    set(window, floating.wanted(other))
    return true
end

-- The windows that one stood beside, kept in tags of it: on which side of which window.
local beside_form = "^mgem%-beside_(%a+)_(0x%x+)$"

-- Returns those, as a list with `side` and `address`, and forgets them.
local function take_beside(window)
    local found = windows.take_tags(windows.together(window), beside_form)
    for place, kept in ipairs(found) do found[place] = { side = kept[1], address = kept[2] } end
    return found
end

-- Returns the windows that are laid out on a workspace, without the given one: of a stack the one in front.
local function others(window, workspace)
    local found = {}
    for _, other in ipairs(hl.get_workspace_windows(workspace)) do
        if other ~= window and not other.floating and windows.in_front(other) then table.insert(found, other) end
    end
    return found
end

--- Looks where a window stands that is laid out. Returns a function to call when it floats, is on another workspace or
--- has closed, and the others have closed up. That one remembers in tags of the window what it stood beside, and
--- returns them.
function floating.leaves(window)
    local workspace = window.workspace.name
    local tags = {}
    local function keep(side, other)
        -- It can close together with this one.
        if not other.mapped then return end
        table.insert(tags, string.format("mgem-beside_%s_%s", side, other.address))
        if window.mapped then windows.tag(window, tags[#tags]) end
    end
    take_beside(window)
    mgem.note(workspace)
    local column = window.layout and window.layout.column and window.layout.column.index
    if column then
        local before, after
        for _, other in ipairs(others(window, workspace)) do
            local index = other.layout and other.layout.column and other.layout.column.index
            if index == column or index == column - 1 then before = other end
            if index == column + 1 then after = other end
        end
        return function()
            if before then keep("right", before) end
            if after then keep("left", after) end
            return tags
        end
    end
    -- In a grid the neighbour is the one that takes the room.
    local x, y = window.at.x + window.size.x / 2, window.at.y + window.size.y / 2
    local left, top, right, bottom = window.at.x, window.at.y, window.at.x + window.size.x, window.at.y + window.size.y
    local sides = {}
    for _, other in ipairs(others(window, workspace)) do
        sides[other.address] = left >= other.at.x + other.size.x and "right" or right <= other.at.x and "left"
            or top >= other.at.y + other.size.y and "down" or bottom <= other.at.y and "up"
    end
    return function()
        local nearest, least
        for _, other in ipairs(others(window, workspace)) do
            local far = math.max(other.at.x - x, x - other.at.x - other.size.x, 0)
                + math.max(other.at.y - y, y - other.at.y - other.size.y, 0)
            if sides[other.address] and (not least or far < least) then nearest, least = other, far end
        end
        if nearest then keep(sides[nearest.address], nearest) end
        return tags
    end
end

--- Has a window that is to be laid out come to where it stood on a workspace, if one that it stood beside is still
--- there. `lay_out` is called to do it, since Hyprland puts a window beside the one that has the keyboard.
function floating.returns(window, workspace, lay_out)
    local near, side
    for _, kept in ipairs(take_beside(window)) do
        for _, other in ipairs(others(window, workspace)) do
            for _, one in ipairs(windows.together(other)) do
                -- Before the one at its left comes the other, as it was.
                if one.address == kept.address and (not near or kept.side == "right") then
                    near, side = other, kept.side
                end
            end
        end
    end
    if near then
        hl.dispatch(hl.dsp.focus({ window = near }))
        if not near.layout or not near.layout.column then
            hl.dispatch(hl.dsp.layout("preselect " .. side:sub(1, 1)))
        end
    end
    lay_out()
    -- In a strip it always comes to the right side.
    if near and side == "left" and near.layout and near.layout.column then
        -- With the whole column, as others can stand above or below that window.
        hl.dispatch(hl.dsp.focus({ window = window }))
        hl.dispatch(hl.dsp.layout("swapcol l"))
    end
end

return floating
