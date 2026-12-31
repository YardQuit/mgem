-- SPDX-License-Identifier: GPL-3.0-or-later
--
-- Tables that are kept in a file, as a reload makes Lua anew.

local kept = {}

-- Returns a value as Lua reads it.
local function written(value)
    if type(value) ~= "table" then return type(value) == "string" and string.format("%q", value) or tostring(value) end
    local parts = {}
    for key, one in pairs(value) do parts[#parts + 1] = "[" .. written(key) .. "] = " .. written(one) end
    return "{ " .. table.concat(parts, ", ") .. " }"
end

--- Writes a table of texts, numbers, booleans and such tables to a file. It is never there by half.
function kept.write(path, value)
    local file = io.open(path .. ".new", "w")
    if not file then return end
    file:write("return ", written(value), "\n")
    file:close()
    os.rename(path .. ".new", path)
end

--- Returns the table that a file has, or nil where there is none. One from before an update of MGEM can have another
--- form, and one that is damaged any.
function kept.read(path)
    local fine, value = pcall(dofile, path)
    return fine and type(value) == "table" and value or nil
end

return kept
