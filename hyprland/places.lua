-- SPDX-License-Identifier: GPL-3.0-or-later
--
-- The places of a layout whose programs were started: which window belongs in which, whatever comes first. modes.lua
-- begins this for a workspace without windows and asks for it when it lays out the strip there. It ends when every
-- place has its window, or in time when the person arranges the windows in another way.
--
-- A program is known by the variable MGEM_PLACE that mgem-shell has started it with, which its processes inherit. One
-- that hands over to a process from before is known by its class. A window has its place in a tag, so that it outlasts
-- a reload, as the rest does in a file.

local windows = dofile("/usr/share/mgem/hypr/windows.lua")

local places = {}

-- For how many seconds a place waits for its program. Later its window is one like any other.
local LIMIT = 60
-- For how many seconds after its first window others of a program go where that one went.
local TOGETHER = 3

-- By the name of the workspace: the name of the `layout`, its `widths`, the `programs` by their places, each with its
-- `key`, its `classes` and when it `came`, and until when they are waited for, `till`. `loose` says that windows have
-- got places that they do not stand in yet, and `arranged` that the person has given them another order, which stays:
-- the programs that are waited for still come to this workspace, as to any strip. `focus` is the address of the window
-- that had the keyboard when this last gave it, "" for none, or false once the person has given it to another.
local held = {}
local path = (os.getenv("XDG_RUNTIME_DIR") or "") .. "/mgem-places.lua"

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
    file:write("return ", written(held), "\n")
    file:close()
end

local function is_waiting(hold)
    return os.time() <= hold.till
end

-- The tags for the place that a window has, and for the one that it gets when the window there goes.
local function tag_of(kind, name, place)
    return string.format("mgem-%s_%s_%d", kind, name, place)
end

-- Returns the place on a workspace that a window has by its tag, or nil. Tags for others are taken away.
local function place_of(window, name)
    local found
    for _, tag in ipairs(window.tags or {}) do
        local workspace, place = tag:match("^mgem%-spot_(%d+)_(%d+)$")
        if workspace == name then found = tonumber(place)
        elseif workspace then windows.untag(window, tag) end
    end
    return found
end

-- Returns the window with a tag, or nil.
local function tagged(tag)
    for _, window in ipairs(hl.get_windows()) do
        if window.mapped and windows.has_tag(window, tag) then return window end
    end
end

local function window_in(name, place)
    return tagged(tag_of("spot", name, place))
end

-- Lets windows have the keyboard again that were kept from it as they opened.
local function release()
    for _, window in ipairs(hl.get_windows()) do
        if windows.has_tag(window, "mgem-quiet") then
            hl.dispatch(hl.dsp.window.set_prop({ prop = "no_focus", value = "unset", window = window }))
            windows.untag(window, "mgem-quiet")
        end
    end
end

-- Returns what the process of a window was started with as MGEM_PLACE, or nil. The file of a process that is
-- another's cannot be read.
local function key_of(window)
    local file = window.pid > 1 and io.open("/proc/" .. window.pid .. "/environ", "r")
    if not file then return nil end
    local text = file:read("a")
    file:close()
    return text and ("\0" .. text):match("\0MGEM_PLACE=([%w-]+)")
end

local function has_class(window, program)
    for _, class in ipairs(program.classes) do
        if class:lower() == (window.initial_class or ""):lower() then return true end
    end
    return false
end

-- Returns the place that waits for a window and the one whose program it is of, each a table with `hold`, `name` of the
-- workspace, `place` and `window`, the one that is there. Either can be nil.
local function find(window)
    local key, wanted, own = key_of(window), nil, nil
    for name, hold in pairs(held) do
        for place = 1, is_waiting(hold) and #hold.widths or 0 do
            local program = hold.programs[place]
            if program then
                local found = { hold = hold, name = name, place = place, window = window_in(name, place) }
                if key == program.key then own = found
                elseif not found.window and not wanted and has_class(window, program) then wanted = found end
            end
        end
    end
    if own and not own.window then wanted = own end
    return wanted, own
end

-- Returns the name of the workspace that a window which opens belongs on, or nil when that is where the person is.
-- `wanted` and `own` are what `find` has found.
local function home_of(window, wanted, own)
    local came = own and own.hold.programs[own.place].came
    if windows.has_tag(window, "mgem-small") then
        -- What a program shows before its window, such as a login. Later ones belong where the person is.
        return own and not came and own.name or nil
    end
    if wanted then return wanted.name end
    return came and os.time() - came <= TOGETHER and own.name or nil
end

-- Brings a window that opens to the workspace of its layout.
local function bring(window, name)
    -- It opened in the stack that is in use.
    if window.group and window.group.size > 1 then window.group:remove(window) end
    if window.workspace.name ~= name then
        hl.dispatch(hl.dsp.window.move({ workspace = name, follow = false, window = window }))
    end
end

local function give(window, name, place)
    windows.tag(window, tag_of("spot", name, place))
    held[name].loose = true
end

-- Returns the first place on a workspace that has no window and never had a program, or nil. That of a program that
-- did not come is let go, and takes no other window.
local function free_place(name)
    local hold = held[name]
    for place = 1, hold and #hold.widths or 0 do
        if not hold.programs[place] and not window_in(name, place) then return place end
    end
end

--- Whether the programs of a layout were started on a workspace and none has shown a window so far.
function places.waits(name, layout)
    local hold = held[name]
    if not hold or hold.layout ~= layout or not is_waiting(hold) then return false end
    for _, program in pairs(hold.programs) do
        if program.came then return false end
    end
    return next(hold.programs) ~= nil
end

--- Forgets the places on a workspace. Its windows are those of any strip from then on.
function places.drop(name)
    if not held[name] then return end
    held[name] = nil
    for _, window in ipairs(hl.get_windows()) do
        for _, tag in ipairs(window.tags or {}) do
            if tag:match("^mgem%-spot_" .. name .. "_") or tag:match("^mgem%-next_" .. name .. "_") then
                windows.untag(window, tag)
            end
        end
    end
    save()
end

--- Keeps the places on a workspace for the programs that are about to be started. `wish` has the name of the `layout`,
--- its `widths` and the `programs` by their places, each with its `key` and its `classes`.
function places.begin(name, wish)
    local used = hl.get_active_window()
    held[name] = { layout = wish.layout, widths = wish.widths, programs = wish.programs, till = os.time() + LIMIT,
        loose = false, focus = used and used.address or "" }
    save()
end

--- Keeps the keyboard from a window that is about to open for a layout. The strip gives it to a new window as soon as
--- that is laid out, which is before places.open.
function places.open_early(window)
    if not next(held) or not home_of(window, find(window)) then return end
    windows.tag(window, "mgem-quiet")
    hl.dispatch(hl.dsp.window.set_prop({ prop = "no_focus", value = "true", window = window }))
end

--- Finds the place of a window that has just opened.
function places.open(window)
    if not next(held) or not window.workspace then return end
    local wanted, own = find(window)
    local home = home_of(window, wanted, own)
    if home then bring(window, home) end
    if windows.has_tag(window, "mgem-small") then return end
    if wanted then
        give(window, wanted.name, wanted.place)
        local taken = wanted.hold.programs[wanted.place]
        taken.came = taken.came or os.time()
    else
        if own then windows.tag(window, tag_of("next", own.name, own.place)) end
        -- Another window of a program that is there is not the next one that the person opens.
        local name, further = window.workspace.name, own and own.window and own.window.pid == window.pid
        local place = not further and not window.floating and free_place(name)
        if place then give(window, name, place) end
        if held[name] and not own then held[name].focus = false end
    end
    -- Hyprland has put it beside the window in use, which can be between two places.
    local here = held[window.workspace.name]
    if here and is_waiting(here) then here.loose = true end
    save()
end

--- Notes that a window closes: the keyboard goes to another by itself.
function places.close(window)
    for _, hold in pairs(held) do
        if hold.focus == window.address then hold.focus = "" end
    end
end

-- Takes places from windows that float by the person's wish, and gives one that has become empty to the window that
-- the same program has opened since.
local function renew(name, hold)
    for _, window in ipairs(hl.get_workspace_windows(name)) do
        local place = place_of(window, name)
        if place and windows.has_tag(window, "mgem-floated") then windows.untag(window, tag_of("spot", name, place)) end
    end
    if not is_waiting(hold) then return end
    for place in pairs(hold.programs) do
        local after = not window_in(name, place) and tagged(tag_of("next", name, place))
        if after and not after.floating and after.workspace.name == name then
            windows.untag(after, tag_of("next", name, place))
            local before = place_of(after, name)
            if before then windows.untag(after, tag_of("spot", name, before)) end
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

-- Whether every place has a window, or none has one, and no program is waited for.
local function is_over(name, hold)
    if is_waiting(hold) then return false end
    local count = 0
    for place = 1, #hold.widths do
        if window_in(name, place) then count = count + 1 end
    end
    return count == 0 or count == #hold.widths
end

-- Lets the windows be as the person has arranged them.
local function leave(hold)
    hold.arranged, hold.focus = true, false
    save()
end

--- Brings the columns of the strip on a workspace in the order of their places, those without one last. `widths` are
--- those of the layout that the workspace has, or nil. `moved` is called with each window that has changed its column.
function places.arrange(name, columns, widths, moved)
    local hold = held[name]
    if not hold then return end
    -- The layout is put to use a moment after this began.
    hold.used = hold.used or widths and #widths == #hold.widths
    if hold.used and #(widths or {}) ~= #hold.widths then
        places.drop(name)
        return
    end
    if hold.arranged and not is_waiting(hold) then places.drop(name) end
    if hold.arranged or columns[1] and columns[1][1].workspace.has_fullscreen then return end
    renew(name, hold)
    local found = places_in(columns, name)
    if not found then
        leave(hold)
        return
    end
    local fronts = {}
    for index, column in ipairs(columns) do
        fronts[index] = { window = column[1], place = found[index] or math.huge }
    end
    for index = 2, #fronts do
        for at = index, 2, -1 do
            local one, other = fronts[at], fronts[at - 1]
            if one.place >= other.place or other.place == math.huge and not hold.loose then break end
            if not hold.loose then
                -- The person has moved a window past another.
                leave(hold)
                return
            end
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
    local hold = held[name]
    local found = hold and not hold.arranged and #hold.widths == count and places_in(columns, name)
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

--- Gives the keyboard to the first place on the workspace in view, unless the person has given it to another window.
--- To be called when all have been laid out, and when a workspace comes into view.
function places.finish()
    release()
    local name = hl.get_active_workspace().name
    local hold = held[name]
    if not hold or hold.focus == false or not is_waiting(hold) then return end
    local first
    for place = #hold.widths, 1, -1 do first = window_in(name, place) or first end
    local used = hl.get_active_window()
    if not first or used and used.address == first.address and hold.focus == used.address then return end
    if used and hold.focus ~= used.address and not (hold.focus == "" and place_of(used, name)) then
        hold.focus = false
    else
        hl.dispatch(hl.dsp.focus({ window = first }))
        used = hl.get_active_window()
        -- Nothing gets it while the screen is locked or the launcher has it.
        if used and used.address == first.address then hold.focus = first.address end
    end
    save()
end

--- Reads what was kept before a reload.
function places.start()
    local found, kept = pcall(dofile, path)
    if found and type(kept) == "table" then held = kept end
    release()
end

return places
