-- SPDX-License-Identifier: GPL-3.0-or-later
--
-- The programs that a layout has started, until their windows are there: which workspace each belongs on, which place
-- in the strip, and whether it may have the keyboard. modes.lua begins this for a workspace without windows and asks
-- for the order when it lays out the strip there.
--
-- A program is known by the variable MGEM_PLACE that mgem-shell has started it with, which its processes inherit. One
-- that hands over to a process from before, or hides its variables, is known by its class, and from then on by its
-- process.
--
-- Nothing here moves the keyboard. A window opens with it or without, and whoever has it keeps it. See may_have_it.

local windows = dofile("/usr/share/mgem/hypr/windows.lua")

local places = {}

-- For how many seconds a program is waited for. Later its window is one like any other.
local LIMIT = 60
-- For how many seconds after its first window others of a program go where that one went.
local TOGETHER = 3

-- What is written to the file, as a reload makes Lua anew:
-- `awaited` lists the programs, those that were started first in front. Each has its `key`, its `classes`, its `home`,
--   which is the name of a workspace, when it was `born`, `till` when it is waited for, when it `came`, the `pid` of the
--   process that has shown its last window, and its `place` in the strip for as long as places are kept there.
-- `held` has the places that are kept, by the name of the workspace: the `widths` of the layout, the `programs`, which
--   are the places that had one, whether the workspace has `used` the layout yet, whether a window was `given` the
--   keyboard, and whether the windows are `loose`, which means not in their order yet. The place of a window is in a
--   tag.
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

-- Returns a value as Lua reads it.
local function written(value)
    if type(value) ~= "table" then return type(value) == "string" and string.format("%q", value) or tostring(value) end
    local parts = {}
    for key, one in pairs(value) do parts[#parts + 1] = "[" .. written(key) .. "] = " .. written(one) end
    return "{ " .. table.concat(parts, ", ") .. " }"
end

local function save()
    local file = io.open(path, "w")
    if not file then return end
    file:write("return ", written(state), "\n")
    file:close()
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
        end)
        and all(kept.held, function(hold, name)
            return is_text(name) and type(hold) == "table" and all(hold.widths, is_number)
                and all(hold.programs, function(_, place) return is_number(place) end)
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
-- not let that be read.
local function key_of(window)
    local file = window.pid > 1 and io.open("/proc/" .. window.pid .. "/environ", "r")
    local text = file and file:read("a")
    if file then file:close() end
    return text and (("\0" .. text):match("\0MGEM_PLACE=([%w-]+)") or "")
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
-- only where the process does not tell, as that of a password manager.
local function program_of(window)
    local key, small, own = key_of(window), windows.has_tag(window, "mgem-small"), nil
    for _, one in ipairs(state.awaited) do
        if one.key == key or one.pid == window.pid then own = one end
    end
    if own and not (own.came and own.place and tagged("spot", own.home, own.place)) then return own end
    for _, one in ipairs(state.awaited) do
        if not one.came and has_class(window, one)
            and (not key or not small and (own or is_older(window, one.born))) then
            return one
        end
    end
    return own
end

-- Whether a window that a program has just opened belongs to its start, and so on its workspace.
local function is_of_start(program)
    return not program.came or now() - program.came <= TOGETHER
end

-- Whether a window that opens for a layout may have the keyboard. It must not when the person does something else:
-- another workspace is shown, something else has the keyboard, a window fills the screen, or the person has gone to a
-- window or the desktop since the layout was chosen. Of the windows of a layout only the first gets it. A dialog, such
-- as a login, gets it from its own program too, and leaves the turn of the first window as it is.
local function may_have_it(window, program)
    local workspace, small = hl.get_active_workspace(), windows.has_tag(window, "mgem-small")
    if not workspace or workspace.name ~= program.home or workspace.has_fullscreen or windows.keyboard_taken() then
        return false
    end
    -- Hyprland goes on to call a window the active one while the desktop has the keyboard.
    local used = not mgem.desktop_used and hl.get_active_window()
    if used then return small and (used.pid == window.pid or key_of(used) == program.key) end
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
    for place = 1, hold and #hold.widths or 0 do
        if not hold.programs[place] and not tagged("spot", name, place) then return place end
    end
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
    if not hold or not same(hold.widths, wish.widths) then return false end
    for _, one in ipairs(state.awaited) do
        if one.home == name and one.place then
            local wanted = wish.programs[one.place]
            if one.came or not wanted or not same(one.classes, wanted.classes) then return false end
            count = count + 1
        end
    end
    for _ in pairs(wish.programs) do count = count - 1 end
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

--- Keeps the places on a workspace for the programs that are about to be started. `wish` has the `widths` of the layout
--- and the `programs` by their places, each with its `key` and its `classes`.
function places.begin(name, wish)
    places.drop(name)
    expire()
    local time, programs = now(), {}
    for place, program in pairs(wish.programs) do
        programs[place] = true
        table.insert(state.awaited, { key = program.key, classes = program.classes, home = name, place = place,
            born = time, till = time + LIMIT })
    end
    -- The same program in two places fills the first one first.
    table.sort(state.awaited, function(one, other)
        if one.born ~= other.born then return one.born < other.born end
        return (one.place or 0) < (other.place or 0)
    end)
    state.held[name] = { widths = wish.widths, programs = programs, used = false, given = false, loose = false }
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
    local program = program_of(window)
    if program and is_of_start(program) then
        program.pid = window.pid > 1 and window.pid or nil
        save()
        bring(window, program.home)
    end
    if windows.has_tag(window, "mgem-small") then return end
    local name = window.workspace.name
    local hold = state.held[name]
    if program and program.home == name then
        if hold and not windows.has_tag(window, windows.QUIET) then hold.given = true end
        if program.place then
            local taken = tagged("spot", name, program.place)
            if not taken then give(window, name, program.place)
            else windows.tag(window, tag_of("next", name, program.place)) end
        end
        program.came = program.came or now()
    elseif not window.floating then
        local place = free_place(name)
        if place then give(window, name, place) end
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

-- Returns the place of each column, or nil where one has two.
local function places_in(columns, name)
    local found = {}
    for index, column in ipairs(columns) do
        found[index] = false
        for _, window in ipairs(column) do
            for _, one in ipairs(windows.together(window)) do
                local place = place_of(one, name)
                if place and found[index] and found[index] ~= place then return nil end
                found[index] = place or found[index]
            end
        end
    end
    return found
end

-- Whether nothing more is to come to the places: no program is waited for, and all have a window or none has.
local function is_over(name, hold)
    if is_waiting(name) then return false end
    local count = 0
    for place = 1, #hold.widths do
        if tagged("spot", name, place) then count = count + 1 end
    end
    return count == 0 or count == #hold.widths
end

--- Brings the columns of the strip on a workspace in the order of their places, those without one last. `widths` are
--- those of the layout that the workspace has, or nil. `moved` is called with each window that has changed its column.
--- Once the person has given them another order, or the workspace another layout, no places are kept there.
function places.arrange(name, columns, widths, moved)
    local hold = state.held[name]
    if not hold then return end
    expire()
    -- The layout is put to use a moment after this began.
    local fits = widths ~= nil and same(widths, hold.widths)
    if hold.used and not fits then return places.drop(name) end
    hold.used = hold.used or fits
    if columns[1] and columns[1][1].workspace.has_fullscreen then return end
    renew(name)
    local found = places_in(columns, name)
    if not found then return places.drop(name) end
    local fronts = {}
    for index, column in ipairs(columns) do
        fronts[index] = { window = column[1], place = found[index] or math.huge }
    end
    for index = 2, #fronts do
        for at = index, 2, -1 do
            local one, other = fronts[at], fronts[at - 1]
            if one.place >= other.place or other.place == math.huge and not hold.loose then break end
            -- The person has moved a window past another.
            if not hold.loose then return places.drop(name) end
            hl.dispatch(hl.dsp.window.swap({ target = other.window, window = one.window }))
            fronts[at], fronts[at - 1] = other, one
            moved(one.window)
            moved(other.window)
        end
    end
    hold.loose = false
    if is_over(name, hold) then places.drop(name) else save() end
end

--- Returns the place in the layout for each column of the strip on a workspace, or nil where none are kept. A column
--- without one has the width of the first place that has no window yet, and then of the first ones again. `count` is
--- how many places the layout has now.
function places.of(name, columns, count)
    local hold = state.held[name]
    local found = hold and #hold.widths == count and places_in(columns, name)
    if not found then return nil end
    local rest, used = {}, {}
    for _, place in ipairs(found) do
        if place then used[place] = true end
    end
    for place = 1, count do
        if not used[place] then rest[#rest + 1] = place end
    end
    local extra = 0
    for index, place in ipairs(found) do
        if not place then
            extra = extra + 1
            found[index] = rest[extra] or (extra - #rest - 1) % count + 1
        end
    end
    return found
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
        local fine, kept = pcall(dofile, path)
        if fine and is_state(kept) then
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
