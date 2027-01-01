-- SPDX-License-Identifier: GPL-3.0-or-later
--
-- The programs that a layout has started, until their windows are there: which workspace each belongs on, which place
-- in the strip, and whether it may have the keyboard. modes.lua begins this for a workspace without windows, and
-- strip.lua asks for the order when it lays out the strip there.
--
-- A layout has columns, and a column has one or several windows above each other. Each of those is a place here. They
-- are counted from the top of the first column to the bottom of the last. The programs of a stack share one.
--
-- A program is known by the variable MGEM_PLACE that mgem-shell has started it with, which its processes inherit. One
-- that hands over to a process from before, or hides its variables or writes over them, is known by its class,
-- and from then on by its process.
--
-- Nothing here moves the keyboard. A window opens with it or without, and whoever has it keeps it. See may_have_it.

local windows = dofile("/usr/share/mgem/hypr/windows.lua")
local files = dofile("/usr/share/mgem/hypr/kept.lua")

local places = {}

-- For how many seconds a program is waited for. Later its window is one like any other.
local LIMIT = 60
-- For how many seconds after its first window others of a program go where that one went.
local TOGETHER = 3

-- What is written to the file, as a reload makes Lua anew:
-- `awaited` lists the programs, those that were started first in front. Each has its `key`, its `classes`, its `home`,
--   which is the name of a workspace, when it was `born`, `till` when it is waited for, when it `came`, the `pid` of the
--   process that has shown its last window, and its `place` in the strip for as long as places are kept there. One of
--   a stack has the name of that as `pile`, its `order` there, and whether it is the one for the `front`. The windows
--   have the first two in a tag, so the stack is found wherever it is by then.
-- `held` has the places that are kept, by the name of the workspace: the `sign` of the layout, as places.sign returns
--   it, the `columns` and the `rows`, which are where each place is, the `programs`, which are the places that had one,
--   the places where the first window `begins` a stack, whether the workspace has `used` the layout yet, whether a
--   window was `given` the keyboard, and whether the windows are `loose`, which means not in their order yet. The place
--   of a window is in a tag.
-- `touched` is when the person last went to a window or to the desktop.
local state = { awaited = {}, held = {}, touched = 0 }
local path = (os.getenv("XDG_RUNTIME_DIR") or "") .. "/mgem-places.lua"

-- The address of the window that last got the keyboard by itself, and the name of the workspace that is shown. A window
-- on another one gets the keyboard from Hyprland as that comes into view, just before it is told of. Neither is a
-- window that the person has gone to.
local giving, shown = nil, nil

-- Hyprland's group.auto_group, which puts a new window in the stack in use, while a window of a layout opens and it is
-- off.
local stacking = nil

-- Returns the first line of a file, or nil where it cannot be read.
local function line_of(name)
    local file = io.open(name, "r")
    if not file then return nil end
    local text = file:read("l")
    file:close()
    return text
end

-- Returns the seconds since the computer started. The clock on the wall can be set.
local function now()
    return tonumber((line_of("/proc/uptime") or ""):match("^[%d.]+")) or 0
end

local function save()
    files.write(path, state)
end

-- Whether a value is a table whose entries all pass a test.
local function all(value, test)
    if type(value) ~= "table" then return false end
    for key, one in pairs(value) do
        if not test(one, key) then return false end
    end
    return true
end

local function is_number(value) return type(value) == "number" end
local function is_text(value) return type(value) == "string" end

-- Whether what a file had is a state as above. One from before an update of MGEM can have another form.
local function is_state(kept)
    return type(kept) == "table" and is_number(kept.touched)
        and all(kept.awaited, function(one, index)
            return is_number(index) and type(one) == "table" and is_text(one.key) and all(one.classes, is_text)
                and is_text(one.home) and is_number(one.born) and is_number(one.till) and is_number(one.came or 0)
                and is_number(one.pid or 0) and is_number(one.place or 0)
                and is_text(one.pile or "") and is_number(one.order or 0) and (one.order ~= nil) == (one.pile ~= nil)
        end)
        and all(kept.held, function(hold, name)
            return is_text(name) and type(hold) == "table" and is_text(hold.sign)
                and all(hold.columns, is_number) and all(hold.rows, is_number)
                and all(hold.programs, function(_, place) return is_number(place) end)
                and all(hold.begins, function(_, place) return is_number(place) end)
        end)
end

-- Forgets the programs that are not waited for any more.
local function expire()
    local time = now()
    for index = #state.awaited, 1, -1 do
        if time > state.awaited[index].till then table.remove(state.awaited, index) end
    end
end

-- Whether a program with a place on this workspace is still waited for.
local function is_waiting(name)
    for _, one in ipairs(state.awaited) do
        if one.home == name and one.place then return true end
    end
    return false
end

-- The tags for the place that a window has, and for the one that it gets when the window there goes.
local function tag_of(kind, name, place)
    return string.format("mgem-%s_%s_%d", kind, name, place)
end

-- Returns the place on a workspace that a window has by its tag, or nil.
local function place_of(window, name)
    for _, tag in ipairs(window.tags or {}) do
        local workspace, place = tag:match("^mgem%-spot_(%d+)_(%d+)$")
        if workspace == name then return tonumber(place) end
    end
end

-- Returns the window on a workspace with a tag for this place there, or nil.
local function tagged(kind, name, place)
    for _, window in ipairs(hl.get_workspace_windows(name)) do
        if window.mapped and windows.has_tag(window, tag_of(kind, name, place)) then return window end
    end
end

-- Returns what the process of a window was started with as MGEM_PLACE, an empty text for nothing, or nil where it does
-- not tell. Some keep their variables from being read, and browsers write over theirs. What they leave can be part of a
-- command line, so a variable that all in a session have shows whether they are still there.
local function key_of(window)
    local file = window.pid > 1 and io.open("/proc/" .. window.pid .. "/environ", "r")
    local text = file and file:read("a")
    if file then file:close() end
    text = "\0" .. (text or "")
    return text:match("\0MGEM_PLACE=([%w-]+)") or text:find("\0XDG_RUNTIME_DIR=", 1, true) and "" or nil
end

-- Whether the process of a window was there before a moment. It counts as such where that is not known.
local function is_older(window, moment)
    local after = (line_of("/proc/" .. window.pid .. "/stat") or ""):match("^.*%)(.*)$")
    local count = 0
    for word in (after or ""):gmatch("%S+") do
        count = count + 1
        -- In hundredths of a second, see proc_pid_stat(5).
        if count == 20 then return tonumber(word) / 100 < moment end
    end
    return true
end

local function has_class(window, program)
    for _, class in ipairs(program.classes) do
        if class:lower() == (window.initial_class or ""):lower() then return true end
    end
    return false
end

-- Returns the program of those waited for that has opened a window, or nil. By its class it is one that has shown none
-- yet, and only where another process can have been handed the start: one from before, one that a layout has started
-- too, or one that does not tell. What the person starts meanwhile is none of these. A small window counts by its class
-- only where the process does not tell and is not from before, as that of a password manager that the layout has started.
local function program_of(window)
    local key, small, own = key_of(window), windows.has_tag(window, "mgem-small"), nil
    for _, one in ipairs(state.awaited) do
        if one.key == key or one.pid == window.pid then own = one end
    end
    if own and not (own.came and own.place and tagged("spot", own.home, own.place)) then return own end
    for _, one in ipairs(state.awaited) do
        if not one.came and has_class(window, one) then
            local older = is_older(window, one.born)
            if small and not key and not older or not small and (not key or own or older) then return one end
        end
    end
    return own
end

-- Whether a window that a program has just opened belongs to its start, and so on its workspace.
local function is_of_start(program)
    return not program.came or now() - program.came <= TOGETHER
end

-- Whether the program that is to be in front of a stack is still to come.
local function awaits_front(pile)
    for _, one in ipairs(state.awaited) do
        if one.pile == pile and one.front and not one.came then return true end
    end
    return false
end

-- Returns the number that a window has in the stack of a layout, and the tag for that, or nil.
local function order_in(window, pile)
    for _, tag in ipairs(window.tags or {}) do
        local own, order = tag:match("^mgem%-pile_(%d+_%d+_%d+)_(%d+)$")
        if own == pile then return tonumber(order), tag end
    end
end

-- Returns a window that has come for a stack of a layout, one that is in a stack if there is any, or nil.
local function piled(pile, but)
    local found
    for _, window in ipairs(hl.get_windows()) do
        if window ~= but and window.mapped and order_in(window, pile) and not (found and found.group) then
            found = window
        end
    end
    return found
end

-- Whether a window that opens for a layout may have the keyboard. It must not when the person does something else:
-- another workspace is shown, something else has the keyboard, a window fills the screen, or the person has gone to a
-- window or the desktop since the layout was chosen. Of the windows of a layout only the first gets it, and of a stack
-- the one for the front, which could not come there any more once another is typed in. None of them does when the stack
-- has gone to another workspace or is hidden. A dialog, such as a login, gets it from its own program too, and leaves
-- the turn of the first window as it is.
local function may_have_it(window, program)
    local workspace, small = hl.get_active_workspace(), windows.has_tag(window, "mgem-small")
    if not workspace or workspace.name ~= program.home or workspace.has_fullscreen or windows.keyboard_taken() then
        return false
    end
    -- Hyprland goes on to call a window the active one while the desktop has the keyboard.
    local used = not mgem.desktop_used and hl.get_active_window()
    if used then return small and (used.pid == window.pid or key_of(used) == program.key) end
    if program.pile and not small then
        local other = piled(program.pile, window)
        if other and other.workspace.name ~= program.home then return false end
        if not program.front and awaits_front(program.pile) then return false end
    end
    local hold = state.held[program.home]
    return state.touched < program.born and (small or not (hold and hold.given))
end

-- Brings a window that opens to the workspace of its layout.
local function bring(window, name)
    if window.workspace.name ~= name then
        hl.dispatch(hl.dsp.window.move({ workspace = name, follow = false, window = window }))
    end
end

local function give(window, name, place)
    windows.tag(window, tag_of("spot", name, place))
    state.held[name].loose = true
end

-- Returns the first place on a workspace that has no window and never had a program, or nil. That of a program that
-- did not come is let go, and takes no other window.
local function free_place(name)
    local hold = state.held[name]
    for place = 1, hold and #hold.columns or 0 do
        if not hold.programs[place] and not tagged("spot", name, place) then return place end
    end
end

-- Puts a window that has just opened with those that have come for its stack before, in the order of the layout. A
-- second one of its program comes right after the first. Returns whether there was a stack for it.
local function pile_up(window, program)
    local other, done = piled(program.pile, window), false
    while other and not done do
        local members, first, barred = windows.together(other), true, false
        local at = #members + 1
        for index = #members, 1, -1 do
            local order = order_in(members[index], program.pile)
            if order and order > program.order then at = index end
            first = first and order ~= program.order
        end
        done, barred = mgem.stacks.open_in(window, other, at, program.front and first)
        if not done and not barred then return false end
        if not done then
            -- It stands by itself, and the others come together without it.
            local _, tag = order_in(other, program.pile)
            windows.untag(other, tag)
            other = piled(program.pile, window)
        end
    end
    windows.tag(window, string.format("mgem-pile_%s_%d", program.pile, program.order))
    return done
end

-- Has the first window at a place that is a stack begin that.
local function begin_stack(hold, place, window)
    if not hold or not hold.begins[place] or window.fullscreen > 0 then return end
    hold.begins[place] = nil
    mgem.stacks.begin(window)
end

--- Notes that the person takes a window out of its stack. What a layout still starts for that comes to those that are
--- left. With none left there is no such stack any more, and it opens like any window of the layout.
function places.part(window)
    local found = windows.take_tags({ window }, "^mgem%-pile_(%d+_%d+_%d+)_%d+$")[1]
    if not found or piled(found[1]) then return end
    for _, one in ipairs(state.awaited) do
        if one.pile == found[1] then one.pile, one.order, one.front = nil, nil, nil end
    end
    save()
end

--- Returns a text that is the same for layouts with the same widths and heights. A layout has `widths`, a list, and
--- `rows`, the heights from top to bottom for each column that has several windows, by its number.
function places.sign(layout)
    local parts = {}
    for column, width in ipairs(layout.widths) do
        parts[column] = width .. (layout.rows[column] and ":" .. table.concat(layout.rows[column], "/") or "")
    end
    return table.concat(parts, " ")
end

-- Returns the places of a layout where the first window begins a stack: those of stacks with one program or none. Where
-- several are to come, the second one makes the first a stack.
local function begins_in(wish)
    local begins = {}
    for place, stack in pairs(wish.stacks) do begins[place] = #stack < 2 or nil end
    return begins
end

-- Whether two lists have the same in the same order.
local function same(one, other)
    return table.concat(one, "\n") == table.concat(other, "\n")
end

--- Whether the programs of a layout were started on a workspace and none has shown a window so far. `wish` is as
--- places.begin has it. The name of the layout does not count, which can have been changed.
function places.waits(name, wish)
    expire()
    local hold, count = state.held[name], 0
    if not hold or hold.sign ~= places.sign(wish) then return false end
    local begins = begins_in(wish)
    for place = 1, #hold.columns do
        if hold.begins[place] ~= begins[place] then return false end
    end
    for _, one in ipairs(state.awaited) do
        if one.home == name and one.place then
            local stack = wish.stacks[one.place]
            local wanted = stack and stack[one.order] or not stack and not one.order and wish.programs[one.place]
            if one.came or not wanted or not same(one.classes, wanted.classes) then return false end
            count = count + 1
        end
    end
    for place in pairs(wish.programs) do
        if place <= #hold.columns then count = count - 1 end
    end
    for place, stack in pairs(wish.stacks) do
        if place <= #hold.columns then count = count - #stack end
    end
    return count == 0
end

--- Forgets the places on a workspace. Its windows are those of any strip from then on. What is still to come opens
--- there all the same, as in any strip.
function places.drop(name)
    if not state.held[name] then return end
    state.held[name] = nil
    for _, one in ipairs(state.awaited) do
        if one.home == name then one.place = nil end
    end
    for _, kind in ipairs({ "spot", "next" }) do
        windows.take_tags(hl.get_windows(), "^mgem%-" .. kind .. "_" .. name .. "_%d+$")
    end
    save()
end

--- Keeps the places on a workspace for the programs that are about to be started. `wish` has the `widths` and the
--- `rows` of the layout, as places.sign has them, and the `programs` by their places, each with its `key` and its
--- `classes`. `stacks` has lists of such programs by the places that are stacks, in the order of the title. Each list
--- says with `front` which one is to be in front, unless that is not known, and is empty for a stack without programs.
--- A program beyond the last place comes to the workspace and has no place there.
function places.begin(name, wish)
    places.drop(name)
    expire()
    local time, programs = now(), {}
    local hold = { sign = places.sign(wish), columns = {}, rows = {}, programs = programs, used = false,
        begins = begins_in(wish), given = false, loose = false }
    for column = 1, #wish.widths do
        for row = 1, wish.rows[column] and #wish.rows[column] or 1 do
            table.insert(hold.columns, column)
            table.insert(hold.rows, row)
        end
    end
    -- Stacks of an earlier layout here can still get windows, also elsewhere by now. So each start names its own.
    local start = string.format("%s_%.0f", name, time * 100)
    local function await(program, place, order, front)
        programs[place] = true
        table.insert(state.awaited, { key = program.key, classes = program.classes, home = name,
            place = place <= #hold.columns and place or nil,
            pile = order and start .. "_" .. place, order = order, front = front,
            born = time, till = time + LIMIT })
    end
    for place, program in pairs(wish.programs) do await(program, place) end
    for place, stack in pairs(wish.stacks) do
        for order, program in ipairs(stack) do await(program, place, order, order == stack.front) end
    end
    -- The same program in two places fills the first one first.
    table.sort(state.awaited, function(one, other)
        if one.born ~= other.born then return one.born < other.born end
        if one.place ~= other.place then return (one.place or 0) < (other.place or 0) end
        return (one.order or 0) < (other.order or 0)
    end)
    state.held[name] = hold
    save()
end

--- Notes that the person has gone to the desktop.
function places.touch()
    expire()
    if #state.awaited == 0 then return end
    state.touched = now()
    save()
end

--- Notes that a window has got the keyboard.
function places.use(window)
    if window and window.workspace and window.workspace.name == shown and window.address ~= giving
        and not windows.has_tag(window, "mgem-small") then
        places.touch()
    end
end

--- Notes that another workspace comes into view.
function places.arrive(workspace)
    shown = workspace and workspace.name
end

--- Keeps a window that is about to open for a layout out of the stack in use, and the keyboard from it unless it may
--- have it. The strip gives it to a new window as soon as that is laid out, which is before places.open.
function places.open_early(window)
    expire()
    local program = #state.awaited > 0 and program_of(window)
    if not program or not is_of_start(program) then return end
    stacking = hl.get_config("group.auto_group")
    hl.config({ group = { auto_group = false } })
    if may_have_it(window, program) then
        giving = window.address
        return
    end
    windows.tag(window, windows.QUIET)
    hl.dispatch(hl.dsp.window.set_prop({ prop = "no_focus", value = "true", window = window }))
end

--- Finds the place of a window that has just opened.
function places.open(window)
    if stacking ~= nil then
        hl.config({ group = { auto_group = stacking } })
        stacking = nil
    end
    expire()
    if not window.workspace or #state.awaited == 0 and not next(state.held) then return end
    local program, in_pile = program_of(window), false
    if program and is_of_start(program) then
        program.pid = window.pid > 1 and window.pid or nil
        save()
        in_pile = program.pile ~= nil and not windows.has_tag(window, "mgem-small") and pile_up(window, program)
        -- The stack can have gone to another workspace since.
        if in_pile then program.came = program.came or now() else bring(window, program.home) end
    end
    if windows.has_tag(window, "mgem-small") then return end
    local name = window.workspace.name
    local hold = state.held[name]
    if program and program.home == name then
        if hold and not windows.has_tag(window, windows.QUIET) then hold.given = true end
        if program.place then
            local taken = tagged("spot", name, program.place)
            if not taken or in_pile and order_in(taken, program.pile) then
                give(window, name, program.place)
                begin_stack(hold, program.place, window)
            else
                windows.tag(window, tag_of("next", name, program.place))
            end
        end
        program.came = program.came or now()
    elseif not window.floating and not in_pile then
        local place = free_place(name)
        if place then
            give(window, name, place)
            begin_stack(hold, place, window)
        end
    end
    -- Hyprland has put it beside the window in use, which can be between two places.
    if hold and is_waiting(name) then hold.loose = true end
    save()
end

--- Notes that a window has come to another workspace. It has no place on the one before any more.
function places.leave(window)
    local name = window.workspace and window.workspace.name
    for _, one in ipairs(windows.together(window)) do
        for _, tag in ipairs(one.tags or {}) do
            local workspace = tag:match("^mgem%-spot_(%d+)_%d+$") or tag:match("^mgem%-next_(%d+)_%d+$")
            if workspace and workspace ~= name then windows.untag(one, tag) end
        end
    end
end

-- Takes places from windows that float by the person's wish, and gives one that has become empty to the window that
-- the same program has opened since, as after a login.
local function renew(name)
    for _, window in ipairs(hl.get_workspace_windows(name)) do
        local place = place_of(window, name)
        if place and windows.has_tag(window, "mgem-floated") then windows.untag(window, tag_of("spot", name, place)) end
    end
    for _, one in ipairs(state.awaited) do
        local place = one.home == name and one.place
        local after = place and not tagged("spot", name, place) and tagged("next", name, place)
        if after and not after.floating then
            windows.untag(after, tag_of("next", name, place))
            give(after, name, place)
        end
    end
end

-- Returns the place of each window in some columns that has one, by its address, or nil where a stack has two.
local function places_in(columns, name)
    local found = {}
    for _, column in ipairs(columns) do
        for _, window in ipairs(column) do
            for _, one in ipairs(windows.together(window)) do
                local place = place_of(one, name)
                local before = found[window.address]
                if place and before and before ~= place then return nil end
                found[window.address] = place or before
            end
        end
    end
    return found
end

-- Whether nothing more is to come to the places: no program is waited for, and all have a window, or none has and no
-- window is to begin a stack.
local function is_over(name, hold)
    if is_waiting(name) then return false end
    local count, begins = 0, false
    for place = 1, #hold.columns do
        if tagged("spot", name, place) then count = count + 1 end
        begins = begins or hold.begins[place] and not hold.programs[place]
    end
    return count == 0 and not begins or count == #hold.columns
end

-- Whether columns stand in the order of their places, and none has windows of two columns of the layout or those of
-- one in another order. Windows without a place can be anywhere.
local function in_order(columns, found, hold)
    local last, last_place = 0, 0
    for _, column in ipairs(columns) do
        local own
        for _, window in ipairs(column) do
            local place = found[window.address]
            if place then
                if place <= last_place or own and hold.columns[place] ~= own then return false end
                own, last_place = hold.columns[place], place
            end
        end
        -- Two columns for one of the layout.
        if own == last then return false end
        last = own or last
    end
    return true
end

-- Returns the columns with each window at its place. Those without one stay under the window that they stand under, or
-- come last.
local function ordered(columns, found, hold)
    local rows, after = {}, {}
    for _, column in ipairs(columns) do
        local place
        for _, window in ipairs(column) do place = place or found[window.address] end
        if not place then table.insert(after, column) end
        for index, window in ipairs(place and column or {}) do
            place = found[window.address] or place
            table.insert(rows, { window = window, place = place, own = found[window.address] ~= nil, index = index })
        end
    end
    table.sort(rows, function(one, other)
        if one.place ~= other.place then return one.place < other.place end
        if one.own ~= other.own then return one.own end
        return one.index < other.index
    end)
    local sorted, last = {}, nil
    for _, row in ipairs(rows) do
        if hold.columns[row.place] ~= last then table.insert(sorted, {}) end
        last = hold.columns[row.place]
        table.insert(sorted[#sorted], row.window)
    end
    return table.move(after, 1, #after, #sorted + 1, sorted)
end

-- Says of each column which one of the layout it is, as `column`, and of one whose windows all have a place which rows
-- these are, as `rows`. A column without a place is the first one that has no window yet, and then the first ones
-- again.
local function name_columns(columns, found, hold)
    local count, used, rest = hold.columns[#hold.columns], {}, {}
    for _, column in ipairs(columns) do
        local rows = {}
        for _, window in ipairs(column) do
            local place = found[window.address]
            if place then
                column.column = hold.columns[place]
                used[column.column] = true
                table.insert(rows, hold.rows[place])
            end
        end
        column.rows = #rows == #column and rows or nil
    end
    for column = 1, count do
        if not used[column] then table.insert(rest, column) end
    end
    local extra = 0
    for _, column in ipairs(columns) do
        if not column.column then
            extra = extra + 1
            column.column = rest[extra] or (extra - #rest - 1) % count + 1
        end
    end
end

--- Returns the columns of the strip on a workspace, each a list of windows from top to bottom, as the places want them,
--- or nil where none are kept. Each says with `column` which one of the layout it is, and with `rows`, where all its
--- windows have a place, which row each window is. `layout` is the one that the workspace has, as places.sign has it,
--- or nil. `back` says that a window has just come back, such as from the full screen, and can stand anywhere. Once the
--- person has given the windows another order, or the workspace another layout, no places are kept there.
function places.arrange(name, columns, layout, back)
    local hold = state.held[name]
    if not hold then return nil end
    expire()
    -- The layout is put to use a moment after this began.
    local fits = layout ~= nil and places.sign(layout) == hold.sign
    if hold.used and not fits then return places.drop(name) end
    hold.used = hold.used or fits
    renew(name)
    local found = places_in(columns, name)
    local loose = hold.loose or back
    if not found or not loose and not in_order(columns, found, hold) then return places.drop(name) end
    -- Tables of its own, as they are written in.
    local wish = {}
    for index, column in ipairs(columns) do wish[index] = table.move(column, 1, #column, 1, {}) end
    if loose then wish = ordered(wish, found, hold) end
    name_columns(wish, found, hold)
    hold.loose = false
    if is_over(name, hold) then places.drop(name) else save() end
    return wish
end

--- Lets windows have the keyboard from now on that were kept from it as they opened. To be called when all have been
--- laid out.
function places.release()
    for _, window in ipairs(hl.get_windows()) do
        if windows.has_tag(window, windows.QUIET) then
            hl.dispatch(hl.dsp.window.set_prop({ prop = "no_focus", value = "unset", window = window }))
            windows.untag(window, windows.QUIET)
        end
    end
end

--- Reads what was kept before a reload.
function places.start()
    if line_of(path) then
        local kept = files.read(path)
        if is_state(kept) then
            state = kept
        else
            -- Hyprland's own log, where print writes, is off as a rule.
            io.stderr:write("mgem: ", path, " is of another form and is passed over\n")
            save()
        end
    end
    places.arrive(hl.get_active_workspace())
    places.release()
end

return places
