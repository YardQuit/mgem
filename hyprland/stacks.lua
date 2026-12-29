-- SPDX-License-Identifier: GPL-3.0-or-later
--
-- Stacks: windows that share one place, of which one is in front. A stack is a group of Hyprland's
-- and stands in a strip, a grid or on a desktop as one window does. mgem-frame draws their shared title.

local windows = dofile("/usr/share/mgem/hypr/windows.lua")

local stacks = {}

-- How far the windows of a stack that is taken apart on a desktop stand from each other, so that
-- each title is seen.
local STEP = 32

local gap, changed = 0, nil

-- Dialogs, accessories and pinned windows stay by themselves.
local function can_stack(window)
    return window and window.mapped and not window.pinned and not windows.has_tag(window, "mgem-small")
end

-- Returns the group of a window that shares it with others.
local function shared(window)
    local group = window and window.group
    return group and group.size > 1 and group or nil
end

local function focus(window)
    hl.dispatch(hl.dsp.focus({ window = window }))
end

local function raise(window)
    hl.dispatch(hl.dsp.window.alter_zorder({ mode = "top", window = window }))
end

local ways = { left = { "x", "y", -1 }, right = { "x", "y", 1 }, up = { "y", "x", -1 }, down = { "y", "x", 1 } }

-- Returns how far another window is on a side of a window, or nil if it is not on that side.
local function distance(window, other, side)
    local along, across, sign = table.unpack(ways[side])
    local function between(axis) return other.at[axis] + other.size[axis] / 2 - window.at[axis] - window.size[axis] / 2 end
    local function reach(axis) return (window.size[axis] + other.size[axis]) / 2 end
    local ahead, beside = between(along) * sign, math.abs(between(across))
    if ahead <= 0 then return nil end
    if window.floating then
        -- Floating windows may lie over each other. Each is on the side that it is furthest to.
        if beside > ahead then return nil end
    elseif ahead < reach(along) - 2 or beside >= reach(across) then
        return nil
    end
    return ahead + beside
end

-- Returns the nearest window on a side that a window can be stacked with.
local function neighbour(window, side)
    local found, nearest = nil, math.huge
    for _, other in ipairs(hl.get_workspace_windows(window.workspace.name)) do
        if other ~= window and other.floating == window.floating and can_stack(other) and windows.in_front(other) then
            local far = distance(window, other, side)
            if far and far < nearest then found, nearest = other, far end
        end
    end
    return found
end

-- Makes a stack with one window left a window again.
local function dissolve(window)
    if window.group and window.group.size == 1 then window.group:remove(window) end
end

-- Stacks a window with its neighbour. It comes in after the one in front.
local function join(window, side)
    local other = neighbour(window, side)
    if not other then return end
    local alone, internal, client = not other.group, other.fullscreen, other.fullscreen_client
    if alone then hl.dispatch(hl.dsp.group.toggle({ window = other })) end
    local group = other.group
    if not group.locked and not group.denied then group:add(window) end
    -- A rule or a lock of all stacks can keep it out as well, which only shows now. All is then as it was.
    if not window.group then
        if alone then
            dissolve(other)
            if internal > 0 then
                hl.dispatch(hl.dsp.window.fullscreen_state({ internal = internal, client = client, window = other }))
            end
        end
        return
    end
    -- It has taken over a stack that filled the screen.
    windows.unfill(window)
    -- From now on its place is that of the stack.
    windows.take_place(window)
    focus(window)
    changed()
end

-- Returns a place a step further down and to the right, or to the other side where the screen ends.
local function step(window, place)
    local left, top, right, bottom = windows.area(window)
    local function further(at, low, high)
        return at + STEP <= high and at + STEP or math.max(low, at - STEP)
    end
    return { x = further(place.x, left, right - place.width), y = further(place.y, top, bottom - place.height),
        width = place.width, height = place.height }
end

-- Puts a window that floats where a stack is on a side of it, as far as the screen has room.
local function put_beside(window, side)
    local place = windows.place(window)
    local title, edge, line = windows.frame(window)
    local along, _, sign = table.unpack(ways[side])
    if along == "x" then
        place.x = place.x + sign * (place.width + 2 * line + gap)
    else
        place.y = place.y + sign * (place.height + title + edge + 2 * line + gap)
    end
    place = windows.fit(window, place)
    -- With no room at all it would hide the stack.
    if math.abs(place.x - window.at.x) < STEP and math.abs(place.y - window.at.y) < STEP then
        place = step(window, windows.place(window))
    end
    windows.put(window, place)
    raise(window)
end

-- Takes the window in use out of its stack and puts it on a side of it.
local function leave(window, side)
    windows.unfill(window)
    local group = window.group
    local rest = group.members[group.current_index + 1] or group.members[group.current_index - 1]
    -- When the first of a stack goes, Hyprland brings the wrong one to the front, which has not the focus.
    if group.current_index == 1 then hl.dispatch(hl.dsp.group.move_window({ forward = true, window = window })) end
    -- Hyprland puts a window that is laid out beside the one in use.
    focus(rest)
    if window.floating then
        group:remove(window)
        put_beside(window, side)
    else
        local strip = window.layout and window.layout.column
        if not strip then hl.dispatch(hl.dsp.layout("preselect " .. side:sub(1, 1))) end
        group:remove(window)
        -- In a strip that is always the right side.
        if strip and side == "left" then hl.dispatch(hl.dsp.window.swap({ target = rest, window = window })) end
    end
    dissolve(rest)
    focus(window)
    changed()
end

-- Makes a window of each in a stack: side by side in the order of the stack, or on a desktop one
-- behind the other with the one in front as the last.
local function take_apart(window)
    windows.unfill(window)
    local group, members = window.group, window.group.members
    if window.floating then
        local place = windows.place(window)
        for _, one in ipairs(members) do
            if one ~= window then
                group:remove(one)
                windows.put(one, place)
                raise(one)
                place = step(one, place)
            end
        end
        dissolve(window)
        windows.put(window, place)
        raise(window)
    else
        focus(members[1])
        for index = #members, 2, -1 do group:remove(members[index]) end
        dissolve(members[1])
    end
    focus(window)
    changed()
end

--- Makes the window in use a stack, which others can come to, or takes its stack apart.
function stacks.toggle()
    local window = hl.get_active_window()
    if shared(window) then return take_apart(window) end
    if can_stack(window) then hl.dispatch(hl.dsp.group.toggle({ window = window })) end
end

--- Takes the window in use to a side, "left", "right", "up" or "down": into a stack with its neighbour,
--- to the next place in its stack, or out of it. A stack of one becomes a window again.
function stacks.move(side)
    local window = hl.get_active_window()
    local group = window and window.group
    if not group then
        if can_stack(window) then join(window, side) end
        return
    end
    if group.size == 1 then
        dissolve(window)
        return changed()
    end
    local last = side == "right" and group.size or side == "left" and 1 or group.current_index
    if group.current_index == last then return leave(window, side) end
    hl.dispatch(hl.dsp.group.move_window({ forward = side == "right" }))
end

--- Brings the next window of the stack in use to the front, or the one before it. Returns what tells
--- Hyprland to leave the key to the program where there is no stack.
function stacks.turn(forward)
    local window = hl.get_active_window()
    local elsewhere = mgem.desktop_used
    -- A menu or the launcher has the keyboard, though a window is still the active one.
    for _, layer in ipairs(hl.get_layers()) do
        elsewhere = elsewhere or layer.keyboard_interactivity == 1
    end
    if elsewhere or not shared(window) then return { pass_event = true } end
    hl.dispatch(forward and hl.dsp.group.next({ window = window }) or hl.dsp.group.prev({ window = window }))
end

-- Lets the others of a stack go on when a window in it closes. When the first goes, Hyprland brings the
-- wrong one to the front and leaves no window the focus.
local kept = {} -- By address, the windows that are to be in front again, and whether they had the focus.
local function close(window)
    local group = window.group
    if not group or group.size == 1 then return end
    local members, front = group.members, group.current
    local used = front == hl.get_active_window() and not mgem.desktop_used
    -- Of several that close at once, the first has already changed which one is in front.
    for _, one in ipairs(members) do
        if kept[one.address] ~= nil then front, used = one, kept[one.address] end
    end
    local address = front.address
    kept[address] = used
    -- The window leaves its stack right after this event.
    hl.timer(function()
        kept[address] = nil
        local rest = front.mapped and front
        for _, one in ipairs(members) do
            rest = rest or one.mapped and (one.group and one.group.current or one)
        end
        if rest then
            for index, one in ipairs(rest.group and rest.group.members or {}) do
                if one == rest and not windows.in_front(one) then
                    hl.dispatch(hl.dsp.group.active({ index = index, window = one }))
                end
            end
            if used then focus(rest) end
            dissolve(rest)
        end
        changed()
    end, { timeout = 1, type = "oneshot" })
end

--- Begins to look after the stacks. `look` is as in mgem.lua, and `follow` is called when windows
--- have come to a stack or left one.
function stacks.start(look, follow)
    windows.start(look)
    gap, changed = look.gap, follow
    hl.on("window.close", close)
end

return stacks
