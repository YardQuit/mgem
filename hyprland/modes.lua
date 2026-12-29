-- SPDX-License-Identifier: GPL-3.0-or-later
--
-- The mode of each workspace: "desktop", where windows float, "strip", where they
-- stand in a row, and "grid", where they share the screen. Small windows, such as
-- dialogs and accessories, float in every mode.
--
-- The modes are kept in a file, so that they outlast a reload and a session, and so
-- that MGEM's programs can follow them.

local modes = {}

-- The numbered workspaces have a mode of their own. Any other is a grid.
local last = 9
local usual = { ["1"] = "desktop", ["2"] = "strip", ["3"] = "grid" }

-- Nothing is laid out on a desktop, but Hyprland gives a new window the size its
-- layout expects, before it knows that the window floats. "scrolling" expects none,
-- so the window opens at its own size.
local layouts = { desktop = "scrolling", strip = "scrolling", grid = "dwindle" }

local chosen, path, look = {}, nil, nil

-- How much of the frame mgem-frame draws in each mode, as WindowMode.qml has it for MGEM's
-- own windows.
local forms = { desktop = "full", strip = "slim", grid = "thin" }

-- Whether the plugin mgem-frame is there. Its rule is unknown without it.
local framed = false

local function has_tag(window, tag)
    for _, found in ipairs(window.tags or {}) do
        -- A star marks a tag that a rule has given.
        if found == tag or found == tag .. "*" then return true end
    end
    return false
end

local function tag(window, name)
    hl.dispatch(hl.dsp.window.tag({ tag = "+" .. name, window = window }))
end

local function load()
    for workspace = 1, last do
        local name = tostring(workspace)
        chosen[name] = usual[name] or "desktop"
    end
    local file = io.open(path, "r")
    if not file then return end
    for name, mode in file:read("a"):gmatch('"(%d+)"%s*:%s*"(%a+)"') do
        if chosen[name] and layouts[mode] then chosen[name] = mode end
    end
    file:close()
end

-- Written beside the file and moved over it, so that nobody reads half of it.
local function save()
    local rows = {}
    for workspace = 1, last do
        rows[workspace] = string.format('    "%d": "%s"', workspace, chosen[tostring(workspace)])
    end
    local file = io.open(path .. ".new", "w")
    if not file then return end
    file:write("{\n", table.concat(rows, ",\n"), "\n}\n")
    file:close()
    os.rename(path .. ".new", path)
end

-- Returns the name of the screen that a workspace is on, if there is one.
local function screen_of(workspace)
    local found = hl.get_workspace(workspace)
    local screen = found and found.monitor
    return screen and screen.name ~= "FALLBACK" and screen.name or nil
end

-- Gives Hyprland its rules for a workspace. A rule with the same name is replaced.
local function set_rules(workspace)
    local mode = chosen[workspace]
    local clean = (mode == "strip" and not look.strip_titles) or (mode == "grid" and not look.grid_titles)
    -- Windows that meet have square corners, and would cast their shadows on each other.
    local meet = mode ~= "desktop" and look.gap == 0
    hl.workspace_rule({
        workspace = workspace,
        layout = layouts[mode],
        default = workspace == "1",
        persistent = usual[workspace] ~= nil,
        -- Without a screen, Hyprland takes one that is kept to the screen in use whenever screens change.
        monitor = usual[workspace] and screen_of(workspace),
        no_rounding = meet,
        no_shadow = meet,
    })
    -- While a window opens, this tag tells one that would be laid out from one that
    -- floats by itself. Without the workspace the rule comes too early to know.
    hl.window_rule({
        name = "laid-out-" .. workspace,
        match = { workspace = workspace, float = false },
        tag = "+mgem-laid-out",
    })
    hl.window_rule({
        name = "float-" .. workspace,
        match = { workspace = workspace },
        enabled = mode == "desktop",
        float = true,
    })
    -- The line is as wide without focus, so that nothing moves when the focus does. One that is not
    -- to be seen has two digits more, which let everything through.
    hl.window_rule({
        name = "clean-" .. workspace,
        match = { workspace = workspace, float = false },
        enabled = clean,
        border_size = look.active_frame and look.frame_width or 1,
        border_color = look.active_frame and string.format("rgb(%s) %s(%s)", look.frame,
            #look.other_frames == 8 and "rgba" or "rgb", look.other_frames)
            or string.format("rgb(%s)", look.ink),
    })
    if framed then
        -- When a window changes one thing, such as its workspace, Hyprland applies only the
        -- rules that ask for it. So each of these fits the right windows by itself.
        hl.window_rule({
            name = "frame-" .. workspace,
            match = { class = "negative:^mgem-.*", workspace = workspace, float = mode == "desktop" },
            ["mgem_frame:form"] = clean and "none" or forms[mode],
        })
        -- In a strip or a grid only small windows float, and the plugin gives them this form.
        hl.window_rule({
            name = "frame-small-" .. workspace,
            match = { class = "negative:^mgem-.*", workspace = workspace, float = true, tag = "mgem-small" },
            ["mgem_frame:form"] = "accessory",
        })
    end
end

-- A window's place on the desktop, kept in a tag of the window while it is laid out.
-- Hyprland's own memory of it is shifted by the layout.
local place_form = "^mgem%-place_(%-?%d+)_(%-?%d+)_(%d+)_(%d+)$"

local function keep_place(window)
    tag(window, string.format("mgem-place_%d_%d_%d_%d", window.at.x, window.at.y, window.size.x, window.size.y))
end

-- Returns the place that was kept, and forgets it.
local function take_place(window)
    for _, found in ipairs(window.tags or {}) do
        local x, y, width, height = found:match(place_form)
        if x then
            hl.dispatch(hl.dsp.window.tag({ tag = "-" .. found, window = window }))
            return { x = tonumber(x), y = tonumber(y), width = tonumber(width), height = tonumber(height) }
        end
    end
end

-- Returns a place for a window that was laid out from the start and has only its
-- tile's: smaller than the screen, a step away from the one before.
local steps = 0
local function new_place(window)
    local monitor = window.monitor
    local width, height = monitor.width / monitor.scale, monitor.height / monitor.scale
    local step = (steps % 6) * 32
    steps = steps + 1
    return {
        x = math.floor(monitor.x + width * 0.1 + step),
        y = math.floor(monitor.y + height * 0.1 + step),
        width = math.floor(math.min(window.size.x, width * 0.6)),
        height = math.floor(math.min(window.size.y, height * 0.65)),
    }
end

-- Hyprland puts a new window in the middle of the screen and knows nothing of its title. This moves
-- one down that has its title under the menu bar, and makes it smaller where it does not fit.
local function show_title(window)
    local monitor = window.monitor
    if not window.floating or not monitor or (window.fullscreen or 0) > 0 then return end
    local title, edge, line = 0, 0, 0
    if framed and not (window.class or ""):match("^mgem%-") then
        -- As in Measures.hpp of mgem-frame.
        title, edge, line = look.font_size + 14, has_tag(window, "mgem-small") and 0 or 17, 1
    end
    local taken = monitor.reserved
    local left, top = monitor.x + taken.left + line, monitor.y + taken.top + title + line
    if window.at.y >= top then return end
    local right = monitor.x + monitor.width / monitor.scale - taken.right - line
    local bottom = monitor.y + monitor.height / monitor.scale - taken.bottom - edge - line
    local width, height = math.min(window.size.x, right - left), math.min(window.size.y, bottom - top)
    if width < window.size.x or height < window.size.y then
        hl.dispatch(hl.dsp.window.resize({ x = math.floor(width), y = math.floor(height), window = window }))
    end
    local x = math.max(left, math.min(window.at.x, right - width))
    hl.dispatch(hl.dsp.window.move({ x = math.floor(x), y = math.ceil(top), window = window }))
end

-- Floats a window or lays it out, as the mode of its workspace asks.
local function settle(window)
    local mode = window.workspace and chosen[window.workspace.name]
    if not mode or window.pinned or has_tag(window, "mgem-small") then return end
    local float = mode == "desktop"
    if window.floating == float then return end
    if (window.fullscreen or 0) > 0 then
        hl.dispatch(hl.dsp.window.fullscreen_state({ internal = 0, client = 0, window = window }))
    end
    if not float then
        keep_place(window)
        hl.dispatch(hl.dsp.window.float({ action = "disable", window = window }))
        return
    end
    local place = take_place(window) or new_place(window)
    hl.dispatch(hl.dsp.window.float({ action = "enable", window = window }))
    hl.dispatch(hl.dsp.window.resize({ x = place.width, y = place.height, window = window }))
    hl.dispatch(hl.dsp.window.move({ x = place.x, y = place.y, window = window }))
end

--- Returns the mode of a workspace, by default the one in use.
function modes.of(workspace)
    return chosen[tostring(workspace or hl.get_active_workspace().name)] or "grid"
end

--- Gives a workspace, by default the one in use, another mode. Its windows follow.
function modes.set(mode, workspace)
    local name = tostring(workspace or hl.get_active_workspace().name)
    if not layouts[mode] or not chosen[name] or chosen[name] == mode then return end
    chosen[name] = mode
    save()
    set_rules(name)
    hl.dispatch(hl.dsp.event("mgem-modes")) -- for Modes.qml, which reads the file again
    for _, window in ipairs(hl.get_workspace_windows(name)) do settle(window) end
end

--- Goes from Desktop to Strip, to Grid and back to Desktop.
function modes.next()
    modes.set(({ desktop = "strip", strip = "grid", grid = "desktop" })[modes.of()])
end

--- Reads the modes from a file and has Hyprland follow them. `values` is the look,
--- as in mgem.lua.
function modes.start(file, values)
    path, look = file, values
    load()
    save()

    framed = hl.get_config("plugin.mgem_frame.ink") ~= nil
    for workspace = 1, last do set_rules(tostring(workspace)) end
    if framed then
        hl.window_rule({ name = "frame-own", match = { class = "^mgem-.*" }, ["mgem_frame:form"] = "none" })
    end

    -- A workspace that is moved by hand stays where it was put.
    local function stay()
        for workspace in pairs(usual) do set_rules(workspace) end
    end
    hl.on("hyprland.start", stay)
    hl.on("workspace.move_to_monitor", function() hl.timer(stay, { timeout = 1, type = "oneshot" }) end)

    hl.on("window.open_early", function(window)
        local numbered = window.workspace and chosen[window.workspace.name]
        if numbered and not has_tag(window, "mgem-laid-out") then tag(window, "mgem-small") end
    end)
    hl.on("window.open", show_title)
    -- Hyprland gives the window a place of its own right after this event.
    hl.on("window.move_to_workspace", function(window)
        hl.timer(function() settle(window) end, { timeout = 1, type = "oneshot" })
    end)
end

return modes
