-- SPDX-License-Identifier: GPL-3.0-or-later
-- Used by layout_stacks.sh: returns how the windows of a workspace stand, from left to right and from top to bottom, as
-- "Left | A B* C | Right~". A star marks the one in front of a stack, and ~ what floats.
return function(name)
    local places = {}
    for _, window in ipairs(hl.get_workspace_windows(name)) do
        if window.mapped and (not window.group or window.group.current == window) then
            local titles = {}
            for _, one in ipairs(window.group and window.group.members or { window }) do
                table.insert(titles, one.title .. (window.group and one == window and "*" or ""))
            end
            table.insert(places, { x = window.at.x, y = window.at.y,
                text = table.concat(titles, " ") .. (window.floating and "~" or "") })
        end
    end
    table.sort(places, function(one, other) return one.x < other.x or one.x == other.x and one.y < other.y end)
    for index, place in ipairs(places) do places[index] = place.text end
    return table.concat(places, " | ")
end
