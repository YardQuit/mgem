-- SPDX-License-Identifier: GPL-3.0-or-later
--
-- What pictures of the screen may have in them, whichever program takes them, and where the windows are in one.
-- ScreenFacts.qml asks for that, and TrueColours.qml for windows that are not dimmed in it.

local pictures = {}

-- What mgem-shell shows over all windows while there may be no picture, and why there may be none.
local closed = { ["mgem-password"] = "password", ["mgem-password-cover"] = "password", ["mgem-dim"] = "dim" }

-- The classes of windows of other programs that ask for a password, however their letters are written: GnuPG's in all
-- its forms, gcr's for the keyring, those for a key of SSH, and those that ask for the rights of an administrator.
local asking = {
    "pinentry.*", "org\\.gnupg\\.pinentry.*",
    "gcr-prompter", "gcr[0-9]*-ssh-askpass", "org\\.gnome\\.keyring\\.systemprompter.*",
    "(org\\.kde\\.)?ksshaskpass", "(gnome-|x11-|lxqt-open)?ssh-askpass.*", "(org\\.kde\\.)?kwalletd.*",
    "(org\\.kde\\.)?polkit-kde-.*", "polkit-(gnome|mate)-authentication-agent-1", "lxqt-policykit-agent",
    "(org\\.hyprland\\.)?hyprpolkitagent",
}

-- Those that take a picture now, by a number for each, and the last number.
-- The numbers begin anew at a reload, so a picture from before it can end the brightness of a later one early.
local taking, last = {}, 0
-- What is put back where Hyprland does the dimming, as without mgem-frame.
local before

-- Has no window be dimmed, or all as they were. What Hyprland draws after this has it.
local function show_true(on)
    local by_plugin = hl.plugin and hl.plugin.mgem_frame and hl.plugin.mgem_frame.true_colours
    if by_plugin then
        by_plugin(on)
    elseif on then
        before = {
            decoration = { dim_inactive = hl.get_config("decoration.dim_inactive"),
                dim_modal = hl.get_config("decoration.dim_modal") },
            animations = { enabled = hl.get_config("animations.enabled") },
        }
        -- They would become bright by and by.
        hl.config({ decoration = { dim_inactive = false, dim_modal = false }, animations = { enabled = false } })
    elseif before then
        hl.config(before)
        before = nil
    end
end

--- Dims no window until `dimmed` is called with the number that this returns, or for five seconds: whoever takes the
--- picture can have been killed.
function pictures.undimmed()
    last = last + 1
    local number = last
    if not next(taking) then show_true(true) end
    taking[number] = true
    hl.timer(function() pictures.dimmed(number) end, { timeout = 5000, type = "oneshot" })
    return number
end

--- Dims the windows again, once nobody else takes a picture.
function pictures.dimmed(number)
    if not taking[number] then return end
    taking[number] = nil
    if not next(taking) then show_true(false) end
end

--- Keeps the questions for a password out of every picture and recording: they are black there. A rule of a person's
--- own can hide more windows in the same way.
function pictures.start()
    hl.layer_rule({ name = "password-unseen", match = { namespace = "^mgem-password$" }, no_screen_share = true })
    hl.window_rule({ name = "asking-unseen", match = { class = "(?i)^(" .. table.concat(asking, "|") .. ")$" },
        no_screen_share = true })
    -- When this file is read again, nobody is left who would dim the windows.
    show_true(false)
end

-- Returns how much there is around what the program of a window draws: at the left, above, at the right and below.
local function around(window)
    local ask = hl.plugin and hl.plugin.mgem_frame and hl.plugin.mgem_frame.around
    if ask then return ask(window.address) end
    -- Without mgem-frame there is Hyprland's line alone, which MGEM's own windows have not.
    local line = (window.class or ""):match("^mgem%-") and 0 or 1
    return line, line, line, line
end

-- How far in front a window is, before those of its kind are compared: over one that fills the screen, that one,
-- one that floats, and one that is laid out.
local function layer_of(window)
    if (window.fullscreen or 0) > 0 then return 3 end
    if window.pinned or window.allowed_over_fullscreen then return 4 end
    return window.floating and 2 or 1
end

--- Returns what is on the screens, as a line of JSON: why they are `closed`, "password" while one is asked for, "dim"
--- while they go off, or an empty text when they are not; the name of the `screen` in use; and the `windows` that can
--- be seen, those in front first. Each has the name of its `screen`, whether it is the one in use, `used`, its `place`
--- there, {left, top, width, height} in units, what is `around` it, {left, above, right, below}, how many pixels a unit
--- has there, `scale`, and an `id` that stays while it is open. A window can lie partly outside its screen. `elsewhere`
--- has the ids of the windows that are open and cannot be seen. `sizes` has the width and height of each screen in
--- pixels by its name, as one sees it when it is turned. `animated` is whether windows go to a new place by and by, in
--- which case `place` is where one is going.
function pictures.seen()
    local shut = ""
    for _, layer in ipairs(hl.get_layers()) do shut = closed[layer.namespace] or shut end
    local found, elsewhere, used = {}, {}, hl.get_active_window()
    for order, window in ipairs(hl.get_windows()) do
        local workspace, monitor = window.workspace, window.monitor
        if window.mapped and not window.hidden and monitor and (window.pinned or workspace and workspace.visible) then
            found[#found + 1] = { window = window, layer = layer_of(window), order = order }
        elseif window.mapped then
            elsewhere[#elsewhere + 1] = string.format("%q", window.stable_id)
        end
    end
    -- Hyprland lists those further in front later.
    table.sort(found, function(one, other)
        if one.layer ~= other.layer then return one.layer > other.layer end
        return one.order > other.order
    end)
    local told = {}
    for _, one in ipairs(found) do
        local window = one.window
        local monitor = window.monitor
        told[#told + 1] = string.format('{"id": %q, "screen": %q, "scale": %.6f, "used": %s, '
            .. '"place": [%.2f, %.2f, %.2f, %.2f], "around": [%.2f, %.2f, %.2f, %.2f]}', window.stable_id, monitor.name,
            monitor.scale, window == used, window.at.x - monitor.x, window.at.y - monitor.y, window.size.x,
            window.size.y, around(window))
    end
    local sizes = {}
    for _, monitor in ipairs(hl.get_monitors()) do
        local width, height = monitor.width, monitor.height
        if monitor.transform % 2 == 1 then width, height = height, width end
        sizes[#sizes + 1] = string.format("%q: [%d, %d]", monitor.name, width, height)
    end
    local screen = hl.get_active_monitor()
    return string.format('{"closed": "%s", "screen": %q, "windows": [%s], "elsewhere": [%s], "sizes": {%s}, '
        .. '"animated": %s}', shut, screen and screen.name or "", table.concat(told, ", "),
        table.concat(elsewhere, ", "), table.concat(sizes, ", "), hl.get_config("animations.enabled") == true)
end

return pictures
