-- SPDX-License-Identifier: GPL-3.0-or-later
--
-- Which windows of a strip stand above each other, and where those belong that are away: hidden, floating, in a stack,
-- or on a workspace that is no strip for now. Hyprland gives each that comes back a column of its own, and takes a
-- window out of its column when it gets the whole screen. So there is a picture of each strip here, with all of them. A
-- window that comes back goes to its place in the picture, and one that is new under the window in use, while the
-- layout has room there.

local windows = dofile("/usr/share/mgem/hypr/windows.lua")
local floating = dofile("/usr/share/mgem/hypr/floating.lua")
local files = dofile("/usr/share/mgem/hypr/kept.lua")

local rows = {}

--- What stands in a picture for a stack that a workspace remembers, which has no window.
rows.STACK = "stack"

-- The pictures, by the name of the workspace. Each has the `sign` of the room that the strip had when it was last laid
-- out, and its `columns` from left to right, each a list of entries from top to bottom. An entry has the `address` of a
-- window, and `here`, which says whether it stands in the strip. A stack is one entry, with the address that it had
-- before it was a stack. The others in it are away and have that address as `within`. One that floats for as long as it
-- is dragged is `free`, and stays where it is put.
-- The file lasts as long as this Hyprland, so it outlasts a reload.
local pictures = {}
local path = string.format("%s/hypr/%s/mgem-rows.lua", os.getenv("XDG_RUNTIME_DIR") or "",
    os.getenv("HYPRLAND_INSTANCE_SIGNATURE") or "")

-- Returns the entries of some columns by their addresses, and the column of each.
local function by_address(columns)
    local entries, where = {}, {}
    for _, column in ipairs(columns) do
        for _, entry in ipairs(column) do
            entries[entry.address], where[entry.address] = entry, column
        end
    end
    return entries, where
end

-- Returns the entry that stands for a stack, of whose windows these are the addresses, or nil.
local function entry_of(entries, addresses)
    local found
    for _, address in ipairs(addresses) do
        local entry = entries[address]
        if entry and entry.here then return entry end
        if entry and not entry.within then found = found or entry end
    end
    return found
end

local function addresses_of(window)
    local list = {}
    for index, one in ipairs(windows.together(window)) do list[index] = one.address end
    return list
end

-- Whether a window that does not stand in the strip on a workspace belongs there: it is somewhere else on it, or
-- hidden. Returns also whether it is being dragged, and not floated for good.
local function belongs(address, name)
    if address == rows.STACK then return true, false end
    local window = hl.get_window("address:" .. address)
    if not window or not window.mapped or not window.workspace then return false, false end
    if window.workspace.name ~= name then return windows.has_tag(window, "mgem-from_" .. name), false end
    return true, window.floating and not floating.wanted(window)
end

local function index_of(list, wanted)
    for index, one in ipairs(list) do
        if one == wanted then return index end
    end
end

-- Returns how many windows of a column stand in the strip.
local function count_here(column)
    local count = 0
    for _, entry in ipairs(column) do
        if entry.here then count = count + 1 end
    end
    return count
end

-- Puts the entries of a picture that some columns do not have to where they were: under the one that was over them,
-- else over the one that was under them, else in a column of their own after that which was at their left.
local function put_back(columns, picture)
    local entries, where = by_address(columns)
    local left
    for _, old in ipairs(picture) do
        local first
        for _, entry in ipairs(old) do first = first or entries[entry.address] end
        for row, entry in ipairs(old) do
            local before, column = old[row - 1], nil
            if not entries[entry.address] then
                if before then
                    column = where[before.address]
                    table.insert(column, index_of(column, entries[before.address]) + 1, entry)
                elseif first then
                    column = where[first.address]
                    table.insert(column, index_of(column, first), entry)
                else
                    column = { entry }
                    table.insert(columns, left and index_of(columns, left) + 1 or 1, column)
                end
                entries[entry.address], where[entry.address] = entry, column
            end
        end
        left = first and where[first.address] or old[1] and where[old[1].address] or left
    end
end

-- Calls a function with each column that has a window in the strip, its index, and for how many windows its place has
-- room.
local function each_shown(columns, room, run)
    local number, index = 0, 1
    while columns[index] do
        if count_here(columns[index]) > 0 then
            run(columns[index], index, room[number % #room + 1])
            number = number + 1
        end
        index = index + 1
    end
end

-- Lets no more windows belong to a column than its place has room for, now that a new one stands there. Those that are
-- away come back as columns of their own, after it.
local function make_room(columns, index, most)
    local column = columns[index]
    for row = #column, 1, -1 do
        if #column <= most then return end
        if not column[row].here then table.insert(columns, index + 1, { table.remove(column, row) }) end
    end
end

-- Puts a new window, which has a column of its own, under the one in the strip that was used last, if there is room.
-- `found` has the windows by the addresses of their entries.
local function add(columns, address, room, found)
    local entries, where = by_address(columns)
    if #where[address] > 1 then return end
    local used
    for other, window in pairs(found) do
        if other ~= address and (not used or window.focus_history_id < found[used].focus_history_id) then
            used = other
        end
    end
    if not used then return end
    local at = index_of(columns, where[address])
    local own = table.remove(columns, at)
    each_shown(columns, room, function(column, index, most)
        if own and column == where[used] and count_here(column) < most then
            table.insert(column, index_of(column, entries[used]) + 1, own[1])
            make_room(columns, index, most)
            own = nil
        end
    end)
    if own then table.insert(columns, at, own) end
end

-- Has the windows fill the places anew, from the left and each place from the top.
local function fill(columns, room)
    local filled = {}
    for _, column in ipairs(columns) do
        for _, entry in ipairs(column) do
            local last = filled[#filled]
            if last and (not entry.here or count_here(last) < room[(#filled - 1) % #room + 1]) then
                table.insert(last, entry)
            else
                table.insert(filled, { entry })
            end
        end
    end
    each_shown(filled, room, function(column, index, most) make_room(filled, index, most) end)
    return filled
end

-- Whether a layout with this sign has room for several windows above each other in a place.
local function splits(sign)
    return sign and sign:find("[^1 ]") ~= nil
end

-- Returns the entries of a picture that still belong to a strip, where `found` has the windows that stand there now.
local function left_of(picture, name, found)
    local columns = {}
    for index, column in ipairs(picture.columns) do
        columns[index] = {}
        for _, entry in ipairs(column) do
            local here, stays, free = found[entry.address] ~= nil, false, false
            if not here then stays, free = belongs(entry.address, name) end
            if here or stays then
                table.insert(columns[index], { address = entry.address, here = here, free = free or nil,
                    within = not here and entry.within or nil })
            end
        end
    end
    return columns
end

--- Returns the columns of the strip on a workspace, each a list of windows from top to bottom, as they are to stand,
--- and a picture of that for rows.keep. `columns` are those that there are. `room` lists for how many windows above
--- each other each place of the layout has room. With `as_is` they stand as they are to.
function rows.wish(name, columns, room, as_is)
    local picture, sign = pictures[name] or { columns = {} }, table.concat(room, " ")
    local entries = by_address(picture.columns)
    local next_columns, found, new, within = {}, {}, {}, {}
    for _, column in ipairs(columns) do
        local list = {}
        for _, window in ipairs(column) do
            local entry = entry_of(entries, addresses_of(window))
            local address = entry and entry.address or window.address
            found[address] = window
            for _, one in ipairs(windows.together(window)) do within[one.address] = address end
            if not entry then table.insert(new, address) end
            -- One that was away goes to where it was.
            if as_is or not entry or entry.here or entry.free then
                table.insert(list, { address = address, here = true })
            end
        end
        if #list > 0 then table.insert(next_columns, list) end
    end
    put_back(next_columns, left_of(picture, name, found))
    if as_is then
        -- It is only drawn.
    elseif picture.sign ~= sign and (splits(sign) or splits(picture.sign)) then
        next_columns = fill(next_columns, room)
    else
        for _, address in ipairs(new) do add(next_columns, address, room, found) end
    end
    local wish, drawn = {}, by_address(next_columns)
    for _, column in ipairs(next_columns) do
        local list = {}
        for _, entry in ipairs(column) do
            if entry.here then table.insert(list, found[entry.address]) end
            -- A stack that is away as a whole stays one.
            local stack = drawn[entry.within]
            entry.within = not entry.here
                and (within[entry.address] or stack and not stack.here and entry.within) or nil
        end
        if #list > 0 then table.insert(wish, list) end
    end
    return wish, { sign = sign, columns = next_columns }
end

-- Returns a text that is the same for the same pictures.
local function written(picture)
    local parts = { picture and picture.sign or "" }
    for _, column in ipairs(picture and picture.columns or {}) do
        for _, entry in ipairs(column) do
            local state = entry.here and "+" or entry.free and "~" or "-"
            table.insert(parts, entry.address .. state .. (entry.within or ""))
        end
        table.insert(parts, "|")
    end
    return table.concat(parts, " ")
end

--- Keeps the picture of a strip, once its windows stand so.
function rows.keep(name, picture)
    local changed = written(pictures[name]) ~= written(picture)
    pictures[name] = picture
    if changed then files.write(path, pictures) end
end

--- Returns the windows that stand in a strip now and were away before, and whether one of them was not just dragged, so
--- that it is to go to where it was.
function rows.back(name, columns)
    local entries = by_address(pictures[name] and pictures[name].columns or {})
    local list, belong = {}, false
    for _, column in ipairs(columns) do
        for _, window in ipairs(column) do
            local entry = entry_of(entries, addresses_of(window))
            if entry and not entry.here then
                table.insert(list, window)
                belong = belong or not entry.free
            end
        end
    end
    return list, belong
end

--- Notes that a window is taken out of the strip on its workspace, by the whole screen, or without a window that all
--- are, since the workspace is a strip no longer.
function rows.away(name, window)
    local picture = pictures[name]
    if not picture then return end
    local entries = by_address(picture.columns)
    if window then
        local entry = entry_of(entries, addresses_of(window))
        if entry then entry.here = false end
    else
        for _, entry in pairs(entries) do entry.here = false end
    end
    files.write(path, pictures)
end

-- Takes the entry with an address from a picture.
local function take(picture, address)
    local entries, where = by_address(picture.columns)
    if entries[address] then table.remove(where[address], index_of(where[address], entries[address])) end
end

--- Gives the place that a stack has in the strip on a workspace to another address, that of a window which goes on
--- there or rows.STACK, or with nil to none. `addresses` are those of the windows in the stack.
function rows.hand_over(name, addresses, heir)
    local picture = pictures[name]
    local entry = picture and entry_of(by_address(picture.columns), addresses)
    if not entry or entry.address == heir then return end
    if heir then take(picture, heir) else take(picture, entry.address) end
    entry.address, entry.here = heir or entry.address, entry.here and heir ~= rows.STACK
    files.write(path, pictures)
end

--- Whether a stack that a workspace remembers has a place in the strip there.
function rows.awaits(name)
    return pictures[name] ~= nil and by_address(pictures[name].columns)[rows.STACK] ~= nil
end

--- Notes that a window has left a stack in the strip on a workspace. It stays where it has been put, or with `below`
--- comes under the window that was used last before it, as a new one does, if there is room.
function rows.leave(name, window, below)
    local picture = pictures[name]
    if not picture then return end
    take(picture, window.address)
    if not below then table.insert(picture.columns, { { address = window.address, here = true } }) end
    files.write(path, pictures)
end

-- Whether what the file had for a workspace is a picture.
local function is_picture(picture)
    local function may_be_text(value) return value == nil or type(value) == "string" end
    if type(picture) ~= "table" or type(picture.columns) ~= "table" or not may_be_text(picture.sign) then
        return false
    end
    for _, column in ipairs(picture.columns) do
        if type(column) ~= "table" then return false end
        for _, entry in ipairs(column) do
            if type(entry) ~= "table" or type(entry.address) ~= "string" or not may_be_text(entry.within) then
                return false
            end
        end
    end
    return true
end

--- Reads the pictures from before a reload.
function rows.start()
    for name, picture in pairs(files.read(path) or {}) do
        if type(name) == "string" and is_picture(picture) then pictures[name] = picture end
    end
end

return rows
