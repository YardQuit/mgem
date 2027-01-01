-- SPDX-License-Identifier: GPL-3.0-or-later
--
-- What MGEM's files for Hyprland ask of a window and do to it: its tags, the frame around it, and
-- its place on the desktop. `windows.start` comes first, with the look as in mgem.lua.

local windows = {}

local look = nil

--- The tag of a window that opens for a layout while the person does something else. It is to leave the keyboard and
--- what is seen as they are.
windows.QUIET = "mgem-quiet"

--- Takes the look, and sees whether the plugin mgem-frame is there. Its rules are unknown without it.
function windows.start(values)
    look = values
    --- Whether mgem-frame draws the frames of other programs.
    windows.framed = hl.get_config("plugin.mgem_frame.ink") ~= nil
end

--- Whether a window has a tag, given by hand or by a rule.
function windows.has_tag(window, tag)
    for _, found in ipairs(window.tags or {}) do
        -- A star marks a tag that a rule has given.
        if found == tag or found == tag .. "*" then return true end
    end
    return false
end

--- Returns when a process was started, in seconds since the computer was, or nil for one that is not there. With that a
--- process is told from a later one that has its number.
function windows.started(pid)
    local file = io.open("/proc/" .. pid .. "/stat", "r")
    local line = file and file:read("l")
    if file then file:close() end
    local count = 0
    for word in ((line or ""):match("^.*%)(.*)$") or ""):gmatch("%S+") do
        count = count + 1
        -- In hundredths of a second, see proc_pid_stat(5).
        if count == 20 then return tonumber(word) / 100 end
    end
end

--- Gives a window a tag.
function windows.tag(window, name)
    hl.dispatch(hl.dsp.window.tag({ tag = "+" .. name, window = window }))
end

--- Takes a tag from a window.
function windows.untag(window, name)
    hl.dispatch(hl.dsp.window.tag({ tag = "-" .. name, window = window }))
end

--- Whether a window can be seen: it is alone, or in front of its stack.
function windows.in_front(window)
    return not window.group or window.group.current == window
end

--- Returns the windows of a stack that a window is in, or it alone.
function windows.together(window)
    return window.group and window.group.members or { window }
end

--- Takes the tags of a form from some windows. Returns what the form captures in each, as a list of lists.
function windows.take_tags(list, form)
    local found = {}
    for _, window in ipairs(list) do
        for _, tag in ipairs(window.tags or {}) do
            local parts = { tag:match(form) }
            if parts[1] then
                table.insert(found, parts)
                windows.untag(window, tag)
            end
        end
    end
    return found
end

--- Whether something that is no window has the keyboard alone, such as an open menu of the bar or the launcher.
--- Hyprland then calls a window the active one all the same.
function windows.keyboard_taken()
    for _, layer in ipairs(hl.get_layers()) do
        if layer.keyboard_interactivity == 1 then return true end
    end
    return false
end

--- Calls a function as soon as a window can be given the keyboard, which is at once or when an open menu of the bar has
--- let go of it. Hyprland refuses it before that. After half a second the function is called all the same, for what it
--- does besides.
function windows.when_free(run, tries)
    tries = tries or 50
    if tries == 0 or not windows.keyboard_taken() then return run() end
    hl.timer(function() windows.when_free(run, tries - 1) end, { timeout = 10, type = "oneshot" })
end

--- Keeps what a window has of the full screen, see fullscreen.lua, as it is until its program leaves it: together
--- with what the program was told, or apart from that, whatever the rule of its workspace says.
function windows.hold_fullscreen(window)
    local value = window.fullscreen_client == 2 and tostring(window.fullscreen == 2) or "unset"
    hl.dispatch(hl.dsp.window.set_prop({ prop = "sync_fullscreen", value = value, window = window }))
end

--- Sets how much of the screen a window fills, and what its program is told of that.
function windows.fill(window, internal, client)
    hl.dispatch(hl.dsp.window.fullscreen_state({ internal = internal, client = client, window = window }))
    windows.hold_fullscreen(window)
end

-- What a window was before it got the whole screen, kept in a tag. All of a stack have it, since any
-- can come to the front.
local whole_form = "^mgem%-whole_(%d)_(%d)$"

--- Remembers how much of the screen a window fills now, for when it has had all of it.
function windows.keep_before_whole(window)
    for _, one in ipairs(windows.together(window)) do
        windows.tag(one, string.format("mgem-whole_%d_%d", window.fullscreen, window.fullscreen_client))
    end
end

--- Returns that, a table with `internal` and `client`, and forgets it.
function windows.take_before_whole(window)
    local kept = windows.take_tags(windows.together(window), whole_form)[1]
    return kept and { internal = tonumber(kept[1]), client = tonumber(kept[2]) }
end

--- Lets a window that fills the screen go back to its place. A program that is in full screen within its frame
--- stays that.
function windows.unfill(window)
    if (window.fullscreen or 0) == 0 then return end
    windows.fill(window, 0, window.fullscreen == 1 and window.fullscreen_client == 2 and 2 or 0)
    windows.bring_back(window)
end

-- Returns how much the frame of a floating window takes outside it: the height of the title, that of the
-- edge below, and the width of the line. MGEM's own windows have theirs inside, but for one in a stack.
local function frame(window)
    if not windows.framed or (window.class or ""):match("^mgem%-") and not window.group then return 0, 0, 0 end
    -- As in Measures.hpp of mgem-frame.
    return look.font_size + 14, windows.has_tag(window, "mgem-small") and 0 or 17, 1
end

--- Returns the same as it is seen, for exact sizes: a program that draws its own frame has only the line around it.
--- That is known only once the window has been open for a moment, and without mgem-frame it is taken to have none.
function windows.frame(window)
    local draws = hl.plugin and hl.plugin.mgem_frame and hl.plugin.mgem_frame.draws
    if draws and not draws(window.address) and not (window.class or ""):match("^mgem%-") then return 0, 0, 1 end
    return frame(window)
end

--- Returns the place of a floating window with its frame, a table with x, y, width and height.
function windows.place(window)
    local title, edge, line = frame(window)
    return { x = window.at.x - line, y = window.at.y - title - line,
        width = window.size.x + 2 * line, height = window.size.y + title + edge + 2 * line }
end

--- Puts a floating window at a place, which its frame is to fill.
function windows.put(window, place)
    local title, edge, line = frame(window)
    windows.put_contents(window, math.floor(place.x + line), math.ceil(place.y + title + line),
        math.floor(place.width - 2 * line), math.floor(place.height - title - edge - 2 * line))
end

--- Puts a floating window at a place, without the frame that is around it.
function windows.put_contents(window, x, y, width, height)
    hl.dispatch(hl.dsp.window.resize({ x = width, y = height, window = window }))
    hl.dispatch(hl.dsp.window.move({ x = x, y = y, window = window }))
end

-- A window's place on the desktop, kept in a tag of the window while it is laid out.
-- Hyprland's own memory of it is shifted by the layout.
local place_form = "^mgem%-place_(%-?%d+)_(%-?%d+)_(%d+)_(%d+)$"

--- Returns the tag that has the place of a window.
function windows.place_tag(window)
    local place = windows.place(window)
    return string.format("mgem-place_%d_%d_%d_%d", place.x, place.y, place.width, place.height)
end

--- Returns the place that is in one of some tags, or nil.
function windows.place_in(tags)
    for _, tag in ipairs(tags or {}) do
        local x, y, width, height = tag:match(place_form)
        if x then
            return { x = tonumber(x), y = tonumber(y), width = tonumber(width), height = tonumber(height) }
        end
    end
end

--- Remembers the place of a window, in place of the one before.
function windows.keep_place(window)
    windows.take_place(window)
    windows.tag(window, windows.place_tag(window))
end

--- Returns the place that was kept, and forgets it.
function windows.take_place(window)
    local place = windows.place_in(window.tags)
    windows.take_tags({ window }, place_form)
    return place
end

-- How a window was before it got an exact size: its place, and whether it was laid out. Kept in a tag, as its place is.
local before_form = "^mgem%-before_(%a+)_(%-?%d+)_(%-?%d+)_(%d+)_(%d+)$"

--- Returns how a window was before it got an exact size, a table with `laid` for one that was laid out, and `place`, or
--- nil.
function windows.before_size(window)
    for _, found in ipairs(window.tags or {}) do
        local how, x, y, width, height = found:match(before_form)
        if how then
            return { laid = how == "laid", place = { x = tonumber(x), y = tonumber(y), width = tonumber(width),
                height = tonumber(height) } }
        end
    end
end

--- Returns the same, and forgets it.
function windows.take_before_size(window)
    local kept = windows.before_size(window)
    windows.take_tags({ window }, before_form)
    return kept
end

--- Remembers how a floating window is now, for when it has had an exact size. `laid` says that it was laid out until
--- just now.
function windows.keep_before_size(window, laid)
    windows.take_before_size(window)
    local place = windows.place(window)
    windows.tag(window, string.format("mgem-before_%s_%d_%d_%d_%d", laid and "laid" or "floating", place.x, place.y,
        place.width, place.height))
end

-- Returns the width and height of a monitor as they are seen. Hyprland has those from before it was turned.
local function seen_size(monitor)
    local width, height = monitor.width / monitor.scale, monitor.height / monitor.scale
    if monitor.transform % 2 == 1 then return height, width end
    return width, height
end

-- The size that a window has by itself, kept in a tag as its place is.
local size_form = "^mgem%-size_(%d+)_(%d+)$"

--- Remembers the size that a window has by itself, in place of what it was before.
function windows.keep_size(window, width, height)
    local wanted = string.format("mgem-size_%d_%d", width, height)
    for _, found in ipairs(window.tags or {}) do
        if found:match(size_form) and found ~= wanted then windows.untag(window, found) end
    end
    windows.tag(window, wanted)
end

--- Whether a size was kept for a window, which only MGEM's small programs ask for.
function windows.has_size(window)
    for _, found in ipairs(window.tags or {}) do
        if found:match(size_form) then return true end
    end
    return false
end

--- Returns a place for a window that was laid out from the start: a step away from the one before, and of
--- the size that was kept for it. Without one it has only its tile's, and gets one smaller than the screen.
local steps = 0
function windows.new_place(window)
    local monitor = window.monitor
    local width, height = seen_size(monitor)
    local step = (steps % 6) * 32
    steps = steps + 1
    local place = {
        x = math.floor(monitor.x + width * 0.1 + step),
        y = math.floor(monitor.y + height * 0.1 + step),
        width = math.floor(math.min(window.size.x, width * 0.6)),
        height = math.floor(math.min(window.size.y, height * 0.65)),
    }
    for _, found in ipairs(window.tags or {}) do
        local own_width, own_height = found:match(size_form)
        if own_width then
            place.width, place.height = tonumber(own_width), tonumber(own_height)
            return windows.fit(monitor, place)
        end
    end
    return place
end

--- Returns the left, top, right and bottom of the room that a floating window has on a monitor.
function windows.area(monitor)
    local taken = monitor.reserved
    local width, height = seen_size(monitor)
    return monitor.x + taken.left, monitor.y + taken.top,
        monitor.x + width - taken.right, monitor.y + height - taken.bottom
end

--- Returns the place nearest to one that is all in the room of a monitor, smaller where it has to be.
function windows.fit(monitor, place)
    local left, top, right, bottom = windows.area(monitor)
    local width, height = math.min(place.width, right - left), math.min(place.height, bottom - top)
    return { x = math.max(left, math.min(place.x, right - width)),
        y = math.max(top, math.min(place.y, bottom - height)), width = width, height = height }
end

-- How much of a title is to be on the screen for a window to be dragged by it.
local HOLD = 48

--- Brings a floating window back into its screen, unless enough of its title is there to be dragged.
function windows.bring_back(window)
    if not window.floating or not window.monitor or (window.fullscreen or 0) > 0 then return end
    local left, top, right, bottom = windows.area(window.monitor)
    local place = windows.place(window)
    local held = math.min(place.x + place.width, right) - math.max(place.x, left)
    if held < HOLD or place.y < top or place.y > bottom - look.font_size - 14 then
        windows.put(window, windows.fit(window.monitor, place))
    end
end

--- Hyprland puts a new window in the middle of the screen and knows nothing of its title. This moves
--- one down that has its title under the menu bar, and makes it smaller where it does not fit.
function windows.show_title(window)
    if not window.floating or not window.monitor or (window.fullscreen or 0) > 0 then return end
    local _, top = windows.area(window.monitor)
    local place = windows.place(window)
    if place.y < top then windows.put(window, windows.fit(window.monitor, place)) end
end

return windows
