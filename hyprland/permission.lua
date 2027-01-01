-- SPDX-License-Identifier: GPL-3.0-or-later
--
-- Puts the question for a permission over the window of the program that it is about. The desktop portal hands on which
-- window that is, in a form that only a program with Wayland's own means for it can use, so this goes by the class:
-- that of the ID of the program. The pointer is never on the
-- answers then, and no other window comes over the question but one that fills the screen.

local windows = dofile("/usr/share/mgem/hypr/windows.lua")

local permission = {}

-- Marks the window of a question. Any program can give its own the class of one, and none can give it a tag.
local MARK = "mgem-question"

-- The processes that are about to open a question, by their numbers: when each was started, and the class of the
-- windows over which it goes.
local coming = {}

--- Says that the process with a number is about to open a question, and over the windows of which class, or an empty
--- text. OverWindow.qml does it.
function permission.expect(pid, class)
    -- One can have ended without a window.
    for other, one in pairs(coming) do
        if windows.started(other) ~= one.start then coming[other] = nil end
    end
    local start = windows.started(pid)
    if start then coming[pid] = { start = start, class = class } end
end

-- Returns what was said of the process of a window that has opened, and forgets it, or nil.
local function expected(window)
    local one = coming[window.pid]
    if not one or windows.started(window.pid) ~= one.start then return end
    coming[window.pid] = nil
    return one
end

-- Returns the window of a class that is seen on a workspace, the one that was used last.
local function seen(class, workspace)
    local found
    for _, window in ipairs(hl.get_workspace_windows(workspace.name)) do
        if window.mapped and (window.class or ""):lower() == class:lower() and windows.in_front(window)
            and (not found or window.focus_history_id < found.focus_history_id) then
            found = window
        end
    end
    return found
end

-- How far the pointer is kept from the answers, for a hand that moves a little as it clicks. Less where there is no
-- room.
local MARGINS = { 40, 24, 12 }

-- Returns a place for a window where the pointer is not on its answers, which are in the lowest `strip` units of it:
-- the place itself, or the nearest above or below it. Who clicks slowly at something else would otherwise give an
-- answer.
local function away(place, strip, monitor)
    local pointer = hl.get_cursor_pos()
    if not pointer then return place end
    local _, top, _, bottom = windows.area(monitor)
    for _, margin in ipairs(MARGINS) do
        local above = math.floor(pointer.y - margin - place.height)
        local below = math.ceil(pointer.y + margin + strip - place.height)
        if pointer.x < place.x - margin or pointer.x > place.x + place.width + margin
            or place.y <= above or place.y >= below then
            return place
        end
        local up, down = above >= top, below + place.height <= bottom
        if up or down then
            local nearer = place.y - above < below - place.y
            place.y = (up and (nearer or not down)) and above or below
            return place
        end
    end
    return place
end

--- Begins to place the questions and to keep them on top, with the look as in mgem.lua.
function permission.start(look)
    hl.on("window.open", function(window)
        local question = expected(window)
        if not question then return end
        windows.tag(window, MARK)
        if not window.monitor or not window.workspace then return end
        local place = windows.place(window)
        local under = question.class ~= "" and seen(question.class, window.workspace)
        if under then
            local below = windows.place(under)
            place.x = math.floor(below.x + (below.width - place.width) / 2)
            place.y = math.floor(below.y + (below.height - place.height) / 2)
        end
        -- The buttons of PermissionQuestion.qml with what is below them, and a little more.
        windows.put(window, away(windows.fit(window.monitor, place), look.font_size + 40, window.monitor))
    end)
    -- A window over the question could hide what is asked and leave an answer to be seen.
    local function raise()
        for _, window in ipairs(hl.get_windows()) do
            if window.mapped and windows.has_tag(window, MARK) then
                hl.dispatch(hl.dsp.window.alter_zorder({ mode = "top", window = window }))
            end
        end
    end
    hl.on("window.open", raise)
    hl.on("window.active", raise)
    hl.on("window.fullscreen", raise)
end

return permission
