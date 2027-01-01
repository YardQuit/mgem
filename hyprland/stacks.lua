-- SPDX-License-Identifier: GPL-3.0-or-later
--
-- Stacks: windows that share one place, of which one is in front. A stack is a group of Hyprland's
-- and stands in a strip, a grid or on a desktop as one window does. mgem-frame draws their shared title.
--
-- With "Stacks stay" a stack is still one with a single window left. When that one closes, the workspace remembers the
-- place, and the next window that opens there begins the stack again.

local windows = dofile("/usr/share/mgem/hypr/windows.lua")

local floating = dofile("/usr/share/mgem/hypr/floating.lua")
local files = dofile("/usr/share/mgem/hypr/kept.lua")

local stacks = {}

-- How far the windows of a stack that is taken apart on a desktop stand from each other, so that
-- each title is seen.
local STEP = 32

local gap, follow, stay = 0, nil, false

-- Dialogs and pinned windows stay by themselves.
local can_stack = floating.can_change

-- Returns the group of a window that shares it with others.
local function shared(window)
    local group = window and window.group
    return group and group.size > 1 and group or nil
end

-- To be called when windows have come to a stack or left one.
local function changed()
    follow()
    hl.dispatch(hl.dsp.event("mgem-stacks")) -- for WindowMode.qml, which looks again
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

-- Makes one window a stack or a window again. On a desktop it stays in its place, though the frame
-- of one of MGEM's own is outside it only in a stack.
local function change(window, how)
    local place = window.floating and (window.fullscreen or 0) == 0 and windows.place(window)
    how()
    if place then windows.put(window, place) end
end

local function make(window)
    change(window, function() hl.dispatch(hl.dsp.group.toggle({ window = window })) end)
end

-- Makes a stack with one window left a window again.
local function dissolve(window)
    if window.group and window.group.size == 1 then
        change(window, function() window.group:remove(window) end)
    end
end

-- Takes a window out of its stack. In a strip it still has the tags for the width and height of
-- that, which Hyprland does not give it.
local function take_out(group, window)
    group:remove(window)
    mgem.unmark(window)
end

-- To be called with one of a stack when others have gone from it. One that is left alone is a window again, unless
-- stacks stay.
local function others_gone(window)
    if not stay then dissolve(window) end
end

-- Adds a window that is just opening to a group, as stacks.open_in has it.
local function insert(group, window, at, forward)
    local front = group.current
    local used = front == hl.get_active_window() and not mgem.desktop_used
    forward = forward and not used and (front.fullscreen or 0) == 0
    -- It is nil where mgem-frame is not there, or is older than this file.
    local behind = hl.plugin and hl.plugin.mgem_frame and hl.plugin.mgem_frame.stack_behind
    if behind and not forward then return behind(window.address, front.address, at) end
    group:add(window, at)
    if forward or not window.group then return end
    -- Hyprland has shown the new one for a moment, and taken the keyboard from the one before.
    if used then return focus(front) end
    for index, one in ipairs(group.members) do
        if one == front then hl.dispatch(hl.dsp.group.active({ index = index, window = one })) end
    end
end

--- Makes a window that is just opening a stack of one, which others can come to.
function stacks.begin(window)
    if can_stack(window) and not window.group then make(window) end
end

--- Puts a window that is just opening in the stack of another one, at a place there that is counted from 1. An other
--- one that is in no stack becomes one first. With `forward` the window comes to the front, unless the one there is in
--- use or fills the screen. Whoever has the keyboard keeps it. Returns whether it was done, and if not, whether it is
--- the other one that can be in no stack. A rule or a lock can keep either out, and then all is as it was.
function stacks.open_in(window, other, at, forward)
    local alone, internal, client = not other.group, other.fullscreen, other.fullscreen_client
    -- A window that becomes a stack, or is one no more, goes back to its place.
    local function fill() if internal > 0 then windows.fill(other, internal, client) end end
    if alone then
        make(other)
        fill()
    end
    local group = other.group
    if group and not group.locked and not group.denied then insert(group, window, at, forward) end
    if window.group then
        -- From now on its place is that of the stack.
        mgem.unmark(window)
        floating.follow(window, other)
        return true
    end
    local barred = alone and (not group or group.denied)
    if alone and group then
        dissolve(other)
        fill()
    end
    return false, barred
end

-- Stacks a window with its neighbour. It comes in after the one in front.
local function join(window, side)
    local other = neighbour(window, side)
    if not other then return end
    local alone, internal, client = not other.group, other.fullscreen, other.fullscreen_client
    if alone then make(other) end
    local group = other.group
    if not group.locked and not group.denied then group:add(window) end
    -- A rule or a lock of all stacks can keep it out as well, which only shows now. All is then as it was.
    if not window.group then
        if alone then
            dissolve(other)
            if internal > 0 then
                windows.fill(other, internal, client)
            end
        end
        return
    end
    -- It has taken over a stack that filled the screen.
    windows.unfill(window)
    -- From now on its place is that of the stack, of the same width and height, and it floats where the stack does.
    mgem.unmark(window)
    windows.take_place(window)
    floating.follow(window, other)
    focus(window)
    changed()
end

-- Returns a place a step further down and to the right, or to the other side where the screen ends.
local function step(window, place)
    local left, top, right, bottom = windows.area(window.monitor)
    local function further(at, low, high)
        return at + STEP <= high and at + STEP or math.max(low, at - STEP)
    end
    return { x = further(place.x, left, right - place.width), y = further(place.y, top, bottom - place.height),
        width = place.width, height = place.height }
end

-- Puts a window that comes from the place of its stack on a side of it, as far as the screen has room.
local function put_beside(window, from, side)
    local place = { x = from.x, y = from.y, width = from.width, height = from.height }
    local along, _, sign = table.unpack(ways[side])
    place[along] = place[along] + sign * ((along == "x" and place.width or place.height) + gap)
    place = windows.fit(window.monitor, place)
    -- With no room at all it would hide the stack.
    if math.abs(place.x - from.x) < STEP and math.abs(place.y - from.y) < STEP then place = step(window, from) end
    windows.put(window, place)
    raise(window)
end

-- Takes the window in use out of its stack and puts it on a side of it.
local function leave(window, side)
    windows.unfill(window)
    mgem.part(window)
    local group = window.group
    local rest = group.members[group.current_index + 1] or group.members[group.current_index - 1]
    -- When the first of a stack goes, Hyprland brings the wrong one to the front, which has not the focus.
    if group.current_index == 1 then hl.dispatch(hl.dsp.group.move_window({ forward = true, window = window })) end
    -- Hyprland puts a window that is laid out beside the one in use.
    focus(rest)
    mgem.rows.hand_over(window.workspace.name, { window.address }, rest.address)
    if window.floating then
        local place = windows.place(window)
        take_out(group, window)
        put_beside(window, place, side)
    else
        local strip = window.layout and window.layout.column
        if not strip then hl.dispatch(hl.dsp.layout("preselect " .. side:sub(1, 1))) end
        take_out(group, window)
        -- In a strip that is always the right side. The whole column goes, as others can stand above or below the
        -- stack.
        if strip and side == "left" then
            focus(window)
            hl.dispatch(hl.dsp.layout("swapcol l"))
        end
        if strip then mgem.rows.leave(window.workspace.name, window, side == "down") end
    end
    others_gone(rest)
    focus(window)
    changed()
end

-- Makes a window of each in a stack: side by side in the order of the stack, or on a desktop one
-- behind the other with the one in front as the last.
local function take_apart(window)
    windows.unfill(window)
    local group, members = window.group, window.group.members
    for _, one in ipairs(members) do mgem.part(one) end
    if window.floating then
        local place = windows.place(window)
        for _, one in ipairs(members) do
            if one ~= window then
                take_out(group, one)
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
        local addresses = {}
        for index, one in ipairs(members) do addresses[index] = one.address end
        mgem.rows.hand_over(window.workspace.name, addresses, members[1].address)
        for index = #members, 2, -1 do take_out(group, members[index]) end
        dissolve(members[1])
    end
    focus(window)
    changed()
end

-- The workspaces that remember a stack, by their names: the tags that say where its last window was, see windows.lua
-- and floating.lua. The next window gets them. The file lasts as long as this Hyprland, so it outlasts a reload.
local remembered = {}
local path = string.format("%s/hypr/%s/mgem-stacks.lua", os.getenv("XDG_RUNTIME_DIR") or "",
    os.getenv("HYPRLAND_INSTANCE_SIGNATURE") or "")

-- Returns the place that a remembered stack gets on a workspace, or nil. The screen that it was on may be gone, or have
-- less room by now.
local function place_on(workspace, tags)
    local place = windows.place_in(tags)
    local monitor = workspace and workspace.monitor
    return place and monitor and windows.fit(monitor, place) or place
end

--- Tells mgem-shell by an event which workspaces remember a stack, and the place on the screens where that floats:
--- "mgem-kept-stacks 2 4:100,50,300,200".
function stacks.tell()
    local words = { "mgem-kept-stacks" }
    for name, tags in pairs(remembered) do
        local place = (mgem.of(name) == "desktop" or floating.wanted({ tags = tags }))
            and place_on(hl.get_workspace(name), tags)
        local at = place and string.format(":%.0f,%.0f,%.0f,%.0f", place.x, place.y, place.width, place.height) or ""
        table.insert(words, name .. at)
    end
    hl.dispatch(hl.dsp.event(table.concat(words, " ")))
end

-- Tells it again after a while, in milliseconds, when screens or what they show have changed.
local function tell_after(time)
    if next(remembered) then hl.timer(stacks.tell, { timeout = time, type = "oneshot" }) end
end

-- Takes what the file has of stacks. In one that is damaged that is only what is of the right kind.
local function read()
    for name, tags in pairs(files.read(path) or {}) do
        local fine = type(name) == "string" and type(tags) == "table"
        for _, tag in pairs(fine and tags or {}) do fine = fine and type(tag) == "string" end
        if fine then remembered[name] = tags end
    end
end

-- Has a workspace remember a stack in place of the one before, or with nil as its tags none.
local function remember(name, tags)
    remembered[name] = tags
    files.write(path, remembered)
    stacks.tell()
end

--- Has a workspace, by its name, no longer remember a stack. Returns whether it did.
function stacks.let_go(name)
    if not remembered[name] then return false end
    mgem.rows.hand_over(name, { mgem.rows.STACK }, nil)
    remember(name, nil)
    return true
end

-- Has the workspace of a window that closes remember its stack, of which it is the last. Only numbered ones do: a
-- hidden stack goes with its windows.
local function last_closes(window)
    local name = window.workspace and window.workspace.name or ""
    if not stay or not name:match("^%d+$") then return end
    windows.unfill(window)
    local tags = { floating.wanted(window) and floating.TAG or nil }
    local closed_up
    if window.floating then
        table.insert(tags, windows.place_tag(window))
    else
        closed_up = floating.leaves(window)
        mgem.rows.hand_over(name, { window.address }, mgem.rows.STACK)
        -- That which it had on a desktop.
        for _, tag in ipairs(window.tags or {}) do
            if windows.place_in({ tag }) then table.insert(tags, tag) end
        end
    end
    -- The window goes right after this event.
    hl.timer(function()
        for _, tag in ipairs(closed_up and closed_up() or {}) do table.insert(tags, tag) end
        remember(name, tags)
    end, { timeout = 1, type = "oneshot" })
end

-- Has no stack stand beside a window that has closed: Hyprland can give its address to a new one.
local function forget_neighbour(window)
    for name, tags in pairs(remembered) do
        local left = {}
        for _, tag in ipairs(tags) do
            if not tag:match("^mgem%-beside_%a+_" .. window.address .. "$") then table.insert(left, tag) end
        end
        if #left < #tags then remember(name, left) end
    end
end

-- The windows that are to begin a stack once their workspace is in use, by its name.
local waiting = {}

-- Whether a workspace is in use. The pointer alone makes that of another screen Hyprland's active one, while the window
-- in use stays that.
local function in_use(name)
    local used = hl.get_active_window()
    return hl.get_active_workspace().name == name and (not used or used.workspace.name == name)
end

-- Has a window that opens begin the stack that its workspace remembers, at the place of that one. To put it there
-- takes the keyboard for a moment, so one that opens unseen waits.
local function begin_again(window)
    local name = window.workspace and window.workspace.name
    local tags = remembered[name]
    if not tags or not can_stack(window) then return end
    if not in_use(name) then
        if not waiting[name] or not waiting[name].mapped then
            waiting[name] = window
            mgem.rows.hand_over(name, { mgem.rows.STACK }, window.address)
        end
        return
    end
    -- It would lose the screen. The next window begins the stack.
    if window.fullscreen > 0 then return end
    local used = hl.get_active_window()
    make(window)
    -- A rule with "deny" keeps it out of stacks. One with "barred" is only about those that have windows.
    if not window.group or window.group.denied then return dissolve(window) end
    mgem.rows.hand_over(name, { mgem.rows.STACK }, window.address)
    stacks.let_go(name)
    for _, tag in ipairs(tags) do windows.tag(window, tag) end
    if floating.wanted(window) then mgem.float(window, true) end
    if window.floating then
        windows.take_place(window)
        local place = place_on(window.workspace, tags)
        if place then windows.put(window, place) end
    else
        -- One that has waited stands in its row, and goes back there.
        mgem.rows.away(name, window)
        mgem.switching.passing(function()
            hl.dispatch(hl.dsp.window.float({ action = "enable", window = window }))
            floating.returns(window, name, function()
                hl.dispatch(hl.dsp.window.float({ action = "disable", window = window }))
            end)
        end)
    end
    if used then focus(used) end
    changed()
end

-- To be called when another workspace or window may have come into use. Hyprland gives a window the keyboard right
-- after that.
local function look_for_waiting()
    if not next(waiting) then return end
    hl.timer(function()
        local name = hl.get_active_workspace().name
        if not in_use(name) then return end
        local window = waiting[name]
        waiting[name] = nil
        if window and window.mapped and not window.group and window.workspace.name == name then begin_again(window) end
    end, { timeout = 1, type = "oneshot" })
end

--- Makes the window in use a stack, which others can come to, or takes its stack apart. Where the desktop has the
--- keyboard, its workspace no longer remembers a stack.
function stacks.toggle()
    local window = hl.get_active_window()
    if not window or mgem.desktop_used then
        -- The pointer alone makes the workspace under it the active one.
        -- An mgem-shell from before an update says only true.
        local screen = type(mgem.desktop_used) == "string" and hl.get_monitor(mgem.desktop_used)
        local workspace = screen and screen.active_workspace or hl.get_active_workspace()
        if stacks.let_go(workspace.name) then return end
    end
    if shared(window) then return take_apart(window) end
    if not can_stack(window) then return end
    windows.unfill(window)
    if window.group then
        mgem.part(window)
        dissolve(window)
    else
        make(window)
    end
    changed()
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
        mgem.part(window)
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
    if mgem.desktop_used or windows.keyboard_taken() or not shared(window) then return { pass_event = true } end
    hl.dispatch(forward and hl.dsp.group.next({ window = window }) or hl.dsp.group.prev({ window = window }))
end

-- Lets the others of a stack go on when a window in it closes. When the first goes, Hyprland brings the
-- wrong one to the front and leaves no window the focus.
local kept = {} -- By address, the windows that are to be in front again, and whether they had the focus.
local function close(window)
    local group = window.group
    if not group then return end
    if group.size == 1 then return last_closes(window) end
    local members, front = group.members, group.current
    local used = front == hl.get_active_window() and not mgem.desktop_used
    -- Of several that close at once, the first has already changed which one is in front.
    for _, one in ipairs(members) do
        if kept[one.address] ~= nil then front, used = one, kept[one.address] end
    end
    local address = front.address
    kept[address] = used
    for _, one in ipairs(members) do
        if one ~= window and one.mapped then
            mgem.rows.hand_over(window.workspace.name, { window.address }, one.address)
            break
        end
    end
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
            -- A dialog or another window may have the keyboard by now, and keeps it.
            local now = hl.get_active_window()
            for _, one in ipairs(members) do
                if one == now then now = nil end
            end
            if used and not now then focus(rest) end
            others_gone(rest)
        end
        changed()
    end, { timeout = 1, type = "oneshot" })
end

--- Begins to look after the stacks. `look` is as in mgem.lua, and `after` is called when windows
--- have come to a stack or left one.
function stacks.start(look, after)
    windows.start(look)
    gap, follow, stay = look.gap, after, look.stacks_stay
    if stay then read() else os.remove(path) end
    -- Said without being asked: a command to Hyprland from outside wipes its list of mistakes, which mgem-shell reads
    -- right after the settings. "Hyprland --verify-config" comes here too, has no screens and crashes on a timer.
    if #hl.get_monitors() > 0 then hl.timer(stacks.tell, { timeout = 1, type = "oneshot" }) end
    hl.on("window.open", function(window)
        -- modes.lua lays them out itself once the window is open. Until then it may have to be kept from the keyboard.
        if window.group then hl.dispatch(hl.dsp.event("mgem-stacks")) else begin_again(window) end
    end)
    hl.on("window.close", close)
    hl.on("window.close", forget_neighbour)
    for _, event in ipairs({ "workspace.active", "monitor.focused", "window.active" }) do
        hl.on(event, look_for_waiting)
    end
    hl.on("workspace.active", function() tell_after(1) end)
    -- Hyprland moves workspaces about for a moment then.
    for _, event in ipairs({ "monitor.added", "monitor.removed", "monitor.layout_changed" }) do
        hl.on(event, function() tell_after(200) end)
    end
end

return stacks
