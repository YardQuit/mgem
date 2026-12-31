-- SPDX-License-Identifier: GPL-3.0-or-later
--
-- Exact sizes for windows, in the pixels of the screen, as a recording has them and not as the scale of the screen
-- makes them: 1920 x 1080 at a scale of 1.6 is 1200 x 675 to Hyprland. WindowSizes.qml asks for them.
--
-- What is measured is what the program draws, or that with the frame around it. A program that draws its own frame has
-- it inside, so for that one there is only the line around the window between the two.

local windows = dofile("/usr/share/mgem/hypr/windows.lua")

local sizes = {}

local float = nil

local function rounded(number) return math.floor(number + 0.5) end

-- Returns how many units of length it is from one place where a pixel begins to the next, at a scale such as 1.25.
local function step_for(scale)
    for units = 1, 120 do
        if math.abs(units * scale - rounded(units * scale)) < 0.001 then return units end
    end
    return 1
end

-- Returns how many pixels are seen of a length in units of Hyprland's that begins at `start`, which is counted from the
-- edge of the screen, and has a line of its own at both ends. Each edge comes to the nearest pixel.
local function seen(start, length, line, scale)
    return rounded((start + length) * scale) - rounded(start * scale) + 2 * rounded(line * scale)
end

-- Finds what comes nearest to a number of pixels. Returns where it begins, at `start` or a little before, but not
-- before `least`, then its length, and how many pixels are seen of it. Where a pixel does not begin with a unit, one
-- place can give a length that another cannot. Without a line it begins where a pixel does, since a picture of that
-- part of the screen would cut one.
local function nearest(pixels, start, least, line, scale)
    local begins, length, found
    local step, about = step_for(scale), rounded((pixels - 2 * rounded(line * scale)) / scale)
    for shift = 0, step - 1 do
        local place = start - shift < least and start - shift + step or start - shift
        if line > 0 or math.abs(place * scale - rounded(place * scale)) < 0.001 then
            for units = about - 1, about + 1 do
                local there = seen(place, units, line, scale)
                if not found or math.abs(there - pixels) < math.abs(found - pixels) then
                    begins, length, found = place, units, there
                end
            end
        end
    end
    return begins, length, found
end

-- How a window was before it got a size: its place, and whether it was laid out. Kept in a tag, as its place is.
local before_form = "^mgem%-before_(%a+)_(%-?%d+)_(%-?%d+)_(%d+)_(%d+)$"

-- Returns that, with the tag it is in, or nil.
local function before(window)
    for _, tag in ipairs(window.tags or {}) do
        local how, x, y, width, height = tag:match(before_form)
        if how then
            return { laid = how == "laid", tag = tag, place = { x = tonumber(x), y = tonumber(y),
                width = tonumber(width), height = tonumber(height) } }
        end
    end
end

local function forget(window)
    local kept = before(window)
    if kept then windows.untag(window, kept.tag) end
end

-- Returns the window that a selector of Hyprland's names, or without one that in use, if it is on a screen.
local function named(selector)
    local window
    if selector then window = hl.get_window(selector) else window = hl.get_active_window() end
    return window and window.monitor and window or nil
end

--- Gives a window a size in pixels, `framed` with its frame. One that is laid out floats first, in the middle of
--- the screen. The window is named as Hyprland's selectors do, by default it is the one in use. The program can take a
--- moment to follow, and not all take any size: `sizes.of` tells what came of it. Returns the address of the window, or
--- "null" when it cannot be done.
function sizes.set(selector, width, height, framed)
    local window = named(selector)
    if not window then return "null" end
    windows.unfill(window)
    local laid = not window.floating
    if laid then
        float(window, true)
        if not window.floating then return "null" end
    end
    if laid or not before(window) then
        local place = windows.place(window)
        forget(window)
        windows.tag(window, string.format("mgem-before_%s_%d_%d_%d_%d", laid and "laid" or "floating",
            place.x, place.y, place.width, place.height))
    end

    local monitor, scale = window.monitor, window.monitor.scale
    local title, edge, line = windows.frame(window)
    -- What is measured, in units: with the frame it has the title and the edge, inside the line around all of it.
    local above, below, around = 0, 0, 0
    if framed then above, below, around = title, edge, line end
    -- Where that can be. One that is too large for the screen shows its title, and contents as wide as the screen
    -- are seen whole, with the line beside them outside it.
    local left, top, right, bottom = windows.area(window)
    left, right = left + around, right - around
    top, bottom = top + title + line - above, bottom - edge - line + below
    local about_width, about_height = width / scale - 2 * around, height / scale - 2 * around
    local x, y = window.at.x, window.at.y - above
    if laid then x, y = (left + right - about_width) / 2, (top + bottom - about_height) / 2 end
    x, y = math.max(left, math.min(x, right - about_width)), math.max(top, math.min(y, bottom - about_height))
    local wide, high
    x, wide = nearest(width, math.floor(x) - monitor.x, left - monitor.x, around, scale)
    y, high = nearest(height, math.floor(y) - monitor.y, top - monitor.y, around, scale)
    high = high - above - below
    local function put() windows.put_contents(window, monitor.x + x, monitor.y + y + above, wide, high) end
    put()
    -- One of MGEM's own that has just been floated takes another frame, with another smallest size, and can come out a
    -- pixel off.
    hl.timer(function()
        if window.mapped and window.floating and (window.size.x ~= wide or window.size.y ~= high) then put() end
    end, { timeout = 250, type = "oneshot" })
    return window.address
end

--- Puts a window back to where it was before it got a size: to its place, and among the others if it was laid out.
--- Returns its address, or "null" when there is nothing to put back.
function sizes.back(selector)
    local window = named(selector)
    local kept = window and window.floating and before(window)
    if not kept then return "null" end
    windows.unfill(window)
    forget(window)
    windows.put(window, kept.place)
    if kept.laid then float(window, false) end
    return window.address
end

--- Returns the size of a window in pixels, by default of the one in use, `framed` with its frame where it floats, as a
--- line of JSON, or "null" for no window: its `address`, `width` and `height`, the `scale` of its screen, the `most`
--- that the screen has room for, the `screen` itself, whether there is a frame around it, `outside`, and whether it can
--- be put `back`. With a size that was `wished` for, `nearest` is what the scale allows.
function sizes.of(selector, framed, wished_width, wished_height)
    local window = named(selector)
    if not window then return "null" end
    local scale = window.monitor.scale
    local title, edge, line = windows.frame(window)
    local left, top, right, bottom = windows.area(window)
    local monitor, room_height = window.monitor, bottom - top
    local width, height
    if framed and window.floating then
        width = seen(window.at.x - monitor.x, window.size.x, line, scale)
        height = seen(window.at.y - title - monitor.y, title + window.size.y + edge, line, scale)
    else
        width, height = rounded(window.size.x * scale), rounded(window.size.y * scale)
    end
    if not framed then room_height = room_height - title - edge - 2 * line end
    local screen_width, screen_height = monitor.width, monitor.height
    if monitor.transform % 2 == 1 then screen_width, screen_height = screen_height, screen_width end
    local function best(wished)
        if not wished then return 0 end
        local _, _, found = nearest(wished, 0, 0, framed and line or 0, scale)
        return found
    end
    return string.format('{"address": "%s", "width": %d, "height": %d, "scale": %.4f, "most": [%d, %d], '
        .. '"screen": [%d, %d], "nearest": [%d, %d], "outside": %s, "back": %s}', window.address,
        width, height, scale, rounded((right - left) * scale), rounded(room_height * scale),
        screen_width, screen_height, best(wished_width), best(wished_height),
        title > 0, window.floating and before(window) ~= nil)
end

--- `look` is as in mgem.lua. `lay` is called with a window and whether it is to float, as modes.float is.
function sizes.start(look, lay)
    windows.start(look)
    float = lay
end

return sizes
