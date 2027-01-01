-- SPDX-License-Identifier: GPL-3.0-or-later
--
-- Hyprland as MGEM runs it. mgem-session loads this file and leaves
-- ~/.config/hypr alone, so a Hyprland session of your own stays as it is.
-- Settings of your own go in ~/.config/mgem/hyprland.lua, which is read last.
--
-- The global `mgem` has the modes: mgem.set("grid"), mgem.next() and what else is in
-- modes.lua, mgem.stacks what is in stacks.lua, mgem.sizes what is in sizes.lua,
-- mgem.fullscreen what is in fullscreen.lua, mgem.pictures what is in pictures.lua, mgem.hiding what is in hiding.lua,
-- and mgem.switching what is in switching.lua. A key of your own can use them.

-- mgem-shell keeps the look in this file, made from MGEM's settings. These are the
-- usual values, for a first start.
local look = {
    paper = "fafafa", ink = "000000", desk = "4fc36b", dim = "737373", frame = "ff5a1f",
    other_frames = "737373",
    stack_active = "00000000", stack_active_ink = "00000000", stack_other = "00000000", stack_other_ink = "00000000",
    font = "Cascadia Mono NF", font_size = 14,
    corners = 9, gap = 10,
    -- How windows stand out: the shadow, the dimming of those not in use and of the one behind a question, in percent,
    -- and the width of the black gap around one that lies over others. For all modes, and as it is in each.
    depth = { all = { 22, 8, 25, 0 }, desktop = { 22, 8, 25, 0 }, strip = { 22, 8, 25, 0 }, grid = { 22, 8, 25, 0 } },
    strip_titles = true, grid_titles = true, active_frame = true, frame_width = 3,
    strip_windows = 2, strip_screens = {}, strip_layouts = {}, -- the widths of a layout, by the name of the workspace
    strip_rows = {}, -- the heights in its places with several windows, by that name and the number of the place
    stacks_stay = false, click_focus = true,
    pointer_speed = 0, pointer_acceleration = true, left_handed = false,
    hide_pointer = 0, hide_pointer_typing = false, mouse_natural = false,
    pointers = {},
    pad_natural = true, pad_tap = true, pad_drag = true, pad_drag_lock = false, pad_off_typing = true,
    repeat_delay = 600, repeat_rate = 25,
    layouts = "us", variants = "", key_options = "",
}
local FRAME = "/usr/lib64/mgem/mgem-frame.so"
-- Set when this session has the usual settings: see bin/mgem-session. It is a folder for what would else be the
-- person's.
local usual_only = os.getenv("MGEM_USUAL")
local state = usual_only or (os.getenv("XDG_STATE_HOME") or os.getenv("HOME") .. "/.local/state") .. "/mgem"

-- An error here would leave a desktop without keys and menu bar. So of a file that is damaged, or from another
-- version of MGEM, only what is of the kind that is asked for below is taken.
local function all_are(kind, list)
    for _, value in pairs(list) do
        if type(value) ~= kind then return false end
    end
    return true
end
local usual_depth = look.depth
local found, saved = pcall(dofile, state .. "/hyprland-look.lua")
if found and type(saved) == "table" then
    for name, value in pairs(saved) do
        local wanted = look[name] == nil and "string" or type(look[name])
        if type(value) == wanted then look[name] = value end
    end
    if not all_are("number", look.strip_screens) then look.strip_screens = {} end
    if not all_are("table", look.pointers) then look.pointers = {} end
    for name, usual in pairs(usual_depth) do
        local given = look.depth[name]
        local fine = type(given) == "table" and #given == #usual and all_are("number", given)
        -- One that is no number, or has no end, would stop Hyprland here.
        for _, value in ipairs(fine and given or {}) do fine = fine and value >= 0 and value <= 100 end
        if not fine then look.depth[name] = usual end
    end
    for name, widths in pairs(look.strip_layouts) do
        if type(widths) ~= "table" or #widths == 0 or not all_are("number", widths) then look.strip_layouts[name] = nil end
    end
    for name, places in pairs(look.strip_rows) do
        local fine = type(places) == "table"
        for _, heights in pairs(fine and places or {}) do
            fine = fine and type(heights) == "table" and #heights > 0 and all_are("number", heights)
        end
        if not fine then look.strip_rows[name] = nil end
    end
end
local ink = "rgb(" .. look.ink .. ")"
-- Hyprland has one strength for all workspaces, and at least half for the window behind a question. With mgem-frame
-- each workspace gets those of its mode by modes.lua. Without it, or with one that is older than this file, this is
-- what holds.
local shadow, others, behind = table.unpack(look.depth.all)
local by_plugin = hl.plugin and hl.plugin.mgem_frame and hl.plugin.mgem_frame.depth

hl.monitor({ output = "", mode = "preferred", position = "auto", scale = "auto" })

-- What was said of a screen by the Control Panel or in a file of one's own, by its name.
local rules = {}

-- In a virtual machine, gives each screen the size of its window, from mgem-shell's guest.sh. A size
-- that was chosen stays, and so does the rest of what was said of the screen. `mgem.fit` is this.
local function fit()
    local found_sizes, sizes = pcall(dofile, (os.getenv("XDG_RUNTIME_DIR") or "") .. "/mgem-guest.lua")
    if not found_sizes or type(sizes) ~= "table" then return end
    for _, screen in ipairs(sizes) do
        local said = rules[screen.output] or rules[""] or {}
        if not said.disabled and (said.mode or "preferred") == "preferred" then
            hl.monitor({ output = screen.output, mode = screen.mode, position = said.position or "auto",
                scale = said.scale or "auto", transform = said.transform or 0 })
        end
    end
end

-- The screens that are to be off. They are set as on here, and switch_off has the last word.
local off = {}
local function set_screen(rule, set)
    if not rule.disabled then return set(rule) end
    off[#off + 1] = rule
    local lit = {}
    for name, value in pairs(rule) do lit[name] = value end
    lit.disabled = false
    return set(lit)
end
-- Whether a rule for screens is the one for this screen.
local function is_for(rule, monitor)
    local output = rule.output or ""
    if output ~= "" then
        return monitor.name == output or ("desc:" .. (monitor.description or "")):sub(1, #output) == output
    end
    -- One without a name is for the screens that no other is for.
    for _, other in pairs(rules) do
        if (other.output or "") ~= "" and is_for(other, monitor) then return false end
    end
    return true
end
-- The screens that are on, without the one that Hyprland makes up when there is none.
local function lit_ones()
    local found = {}
    for _, monitor in ipairs(hl.get_monitors()) do
        if monitor.name ~= "FALLBACK" then found[#found + 1] = monitor end
    end
    return found
end
-- Switches off what is to be off, but not the last one. To light that again soon after would be too late: a Hyprland
-- that starts without a screen lights none later, and an mgem-shell that does so stays without a menu bar.
local function switch_off()
    local lit = lit_ones()
    local left = #lit
    for _, screen in ipairs(off) do
        local count = 0
        for _, monitor in ipairs(lit) do
            if is_for(screen, monitor) then count = count + 1 end
        end
        if rules[screen.output or ""] == screen and (count == 0 or count < left) then
            hl.monitor(screen)
            left = left - count
        end
    end
end

-- The screens that have been set up in the Control Panel.
local known, screens = pcall(dofile, state .. "/hyprland-screens.lua")
if known and type(screens) == "table" then
    for _, screen in ipairs(screens) do
        if type(screen) == "table" and type(screen.output) == "string" and pcall(set_screen, screen, hl.monitor) then
            rules[screen.output] = screen
        end
    end
end

-- With the last screen gone, those that were switched off come on again: a laptop's own,
-- say, when the big one is pulled out.
local function light_one()
    if #lit_ones() > 0 then return end
    for _, screen in ipairs(off) do
        screen.disabled = false
        hl.monitor(screen)
    end
end

hl.env("XDG_CURRENT_DESKTOP", "MGEM:Hyprland")
hl.env("XDG_SESSION_DESKTOP", "MGEM")
hl.env("QT_QPA_PLATFORM", "wayland;xcb")
hl.env("KITTY_CONFIG_DIRECTORY", state .. "/kitty") -- mgem-shell writes it; it reads your own too
hl.env("QT_QPA_PLATFORMTHEME", "gtk3") -- colours and font as in GTK
hl.env("XCURSOR_SIZE", "24")
-- What asks for the password of a key. Fedora would choose the one of GNOME, whose window only GNOME Shell can show.
if not os.getenv("PINENTRY_BINARY") then hl.env("PINENTRY_BINARY", "/usr/bin/pinentry-qt") end

hl.config({
    general = {
        gaps_in = look.gap / 2, -- each of two neighbours gives half
        gaps_out = look.gap,
        border_size = 1,
        col = { active_border = ink, inactive_border = ink },
        layout = "dwindle",
    },
    decoration = {
        rounding = look.corners,
        dim_inactive = others > 0,
        dim_strength = others / 100,
        dim_modal = behind > 0 and not by_plugin,
        shadow = {
            enabled = true, -- one of no strength is not drawn
            range = 40,
            render_power = 3,
            color = string.format("rgba(000000%02x)", math.floor(shadow * 2.55 + 0.5)),
            offset = { 0, 14 },
        },
        blur = { enabled = false },
    },
    -- A stack of windows has its title from mgem-frame. The line around it is that of any window.
    group = {
        col = { border_active = ink, border_inactive = ink, border_locked_active = ink, border_locked_inactive = ink },
        groupbar = { enabled = hl.get_config("plugin.mgem_frame.ink") == nil }, -- Hyprland's own, where that is not there
        drag_into_group = 0, -- a window that is let go over a stack stays by itself
    },
    binds = { movefocus_cycles_groupfirst = false }, -- the keys go from stack to stack
    animations = { enabled = false },
    -- Mistakes in the settings are told by mgem-shell, in a notice. Hyprland's own bar says the same over the menu bar.
    debug = { suppress_errors = true },
    dwindle = { preserve_split = true },
    scrolling = { column_width = 1 / look.strip_windows }, -- modes.lua has the screens with a number of their own
    misc = {
        force_default_wallpaper = 0,
        disable_hyprland_logo = true,
        disable_splash_rendering = true,
        background_color = "rgb(" .. look.desk .. ")",
        disable_xdg_env_checks = true, -- the desktop's name above is meant
        disable_watchdog_warning = true, -- bin/mgem-session sees to a crash in place of start-hyprland
        -- mgem-shell switches the screens on again. This is for the case that it has ended.
        key_press_enables_dpms = true,
        mouse_move_enables_dpms = true,
        allow_session_lock_restore = true, -- a new lock screen may take over from one that crashed
    },
    ecosystem = { no_update_news = true, no_donation_nag = true },
    cursor = {
        no_warps = true, -- the pointer stays where the hand left it
        inactive_timeout = look.hide_pointer, -- in seconds, 0 for never
        hide_on_key_press = look.hide_pointer_typing,
    },
    input = {
        follow_mouse = look.click_focus and 2 or 1, -- with 2 the wheel still goes to the window under the pointer
        -- Hyprland would still give the keyboard to the window under the pointer on the way from one that floats to
        -- one that is laid out, and back.
        float_switch_override_focus = 0,
        sensitivity = look.pointer_speed / 10,
        accel_profile = look.pointer_acceleration and "adaptive" or "flat",
        left_handed = look.left_handed,
        natural_scroll = look.mouse_natural,
        kb_layout = look.layouts,
        kb_variant = look.variants,
        kb_options = look.key_options,
        repeat_delay = look.repeat_delay,
        repeat_rate = look.repeat_rate,
        touchpad = {
            natural_scroll = look.pad_natural,
            tap_to_click = look.pad_tap,
            tap_and_drag = look.pad_drag,
            drag_lock = look.pad_drag_lock and 2 or 0, -- 2 waits for a tap, 1 only for a moment
            disable_while_typing = look.pad_off_typing,
        },
    },
})

-- The pointing devices with settings of their own. In all else they follow those above.
for _, own in ipairs(look.pointers) do
    pcall(function()
        hl.device({
            name = own.name,
            sensitivity = own.speed / 10,
            accel_profile = own.acceleration and "adaptive" or "flat",
            left_handed = own.left_handed,
            natural_scroll = own.natural,
        })
    end)
end

-- mgem-frame, a plugin, puts MGEM's title and sizer on other programs. Hyprland loads it once
-- this file has been read, and then reads the file again. If it does not fit this Hyprland,
-- nothing of it is known here and the windows go without.
if hl.get_config("plugin.mgem_frame.ink") then
    hl.config({ plugin = { mgem_frame = {
        paper = "rgb(" .. look.paper .. ")", ink = ink, dim = "rgb(" .. look.dim .. ")",
        font = look.font, font_size = look.font_size,
    } } })
    -- One that is older than this file has no styles, and draws the usual titles.
    if look.title_style and hl.get_config("plugin.mgem_frame.title") then
        hl.config({ plugin = { mgem_frame = { title = look.title_style, tiled_title = look.tiled_title_style } } })
    end
    -- Nor has an older one colours for the title of a stack.
    if hl.get_config("plugin.mgem_frame.stack_active") then
        hl.config({ plugin = { mgem_frame = {
            stack_active = "rgba(" .. look.stack_active .. ")", stack_active_ink = "rgba(" .. look.stack_active_ink .. ")",
            stack_other = "rgba(" .. look.stack_other .. ")", stack_other_ink = "rgba(" .. look.stack_other_ink .. ")",
        } } })
    end
    -- Gliff draws its own header, but with no title and no close box in it.
    hl.window_rule({ name = "frame-gliff", match = { class = "^gliff$" }, ["mgem_frame:always"] = true })
end
local plugin = io.open(FRAME, "r")
if plugin then
    plugin:close()
    hl.plugin.load(FRAME)
end

-- MGEM's own windows draw their outer line themselves.
hl.window_rule({ name = "own-line", match = { class = "^mgem-.*" }, border_size = 0 })

-- One that is open already comes to the front when it is asked for again.
hl.window_rule({ name = "own-front", match = { class = "^mgem-.*" }, focus_on_activate = true })

-- What mgem-shell shows floats in every mode, as dialogs do, and does not open in the stack in use.
hl.window_rule({ name = "shell-floats", match = { class = "^mgem-shell$" }, float = true, tag = "+mgem-small", group = "barred" })

-- A window in full screen, also within its frame, and a film are never dimmed. In both kinds of full screen the program
-- has been told of it, see fullscreen.lua.
for name, match in pairs({ full = { fullscreen_state_client = 2 }, film = { content = "video" } }) do
    hl.window_rule({ name = "bright-" .. name, match = match, no_dim = true })
end
-- Of MGEM's own windows those that belong to another one ask something, and have no way to say so.
if by_plugin then hl.window_rule({ name = "own-asks", match = { class = "^mgem-.*" }, ["mgem_frame:asks"] = true }) end

-- So does a question that the desktop portal asks for a program. A picture that it allows is taken at once, without it,
-- and so are the frozen screens on which a part to share is drawn.
hl.window_rule({ name = "permission-floats", match = { class = "^mgem-(permission|share)$" }, float = true,
    tag = "+mgem-small", group = "barred", no_anim = true })
-- So does the window in which files are chosen for another program.
hl.window_rule({ name = "chooser-floats", match = { class = "^mgem-chooser$" }, float = true, tag = "+mgem-small",
    group = "barred" })

local windows = dofile("/usr/share/mgem/hypr/windows.lua")
mgem = dofile("/usr/share/mgem/hypr/modes.lua")
mgem.start(state .. "/modes.json", look)
mgem.fit = fit
mgem.always_float("mgem-screenshot")
-- What fades away would be in the picture that it made room for: this window, and the seconds before a picture.
hl.window_rule({ name = "screenshot-gone", match = { class = "^mgem-screenshot$" }, no_anim = true })
hl.layer_rule({ name = "countdown-gone", match = { namespace = "^mgem-countdown$" }, no_anim = true })

-- Someone logs out, by MGEM or by a key or program of their own. bin/mgem-session looks for the file, as an end without
-- it soon after the start is a fault. This does not come when Hyprland crashes or is told to stop from outside.
hl.on("hyprland.shutdown", function()
    local file = io.open((os.getenv("XDG_RUNTIME_DIR") or "") .. "/mgem-leaves", "w")
    if file then file:close() end
end)

-- Lets a program come to the front for two seconds. Otherwise its window is only marked when it wants that.
local letting, usual = 0, nil
function mgem.let_forward()
    if letting == 0 then usual = hl.get_config("misc.focus_on_activate") end
    letting = letting + 1
    hl.config({ misc = { focus_on_activate = true } })
    hl.timer(function()
        letting = letting - 1
        if letting == 0 then hl.config({ misc = { focus_on_activate = usual } }) end
    end, { timeout = 2000, type = "oneshot" })
end

mgem.permission = dofile("/usr/share/mgem/hypr/permission.lua")
mgem.permission.start(look)

mgem.sizes = dofile("/usr/share/mgem/hypr/sizes.lua")
mgem.sizes.start(look, mgem.float)

mgem.fullscreen = dofile("/usr/share/mgem/hypr/fullscreen.lua")
mgem.fullscreen.start(look)

mgem.pictures = dofile("/usr/share/mgem/hypr/pictures.lua")
mgem.pictures.start()

mgem.stacks = dofile("/usr/share/mgem/hypr/stacks.lua")
mgem.stacks.start(look, mgem.follow)

mgem.hiding = dofile("/usr/share/mgem/hypr/hiding.lua")
mgem.hiding.start(look)
mgem.switching = dofile("/usr/share/mgem/hypr/switching.lua")

-- The keys that were chosen in the Shortcuts window.
local bound, chosen = pcall(dofile, state .. "/hyprland-keys.lua")
local keys = dofile("/usr/share/mgem/hypr/keys.lua")
keys.start(bound and type(chosen) == "table" and chosen or {})

-- Hyprland learns how far a window's shadow reaches by drawing it, and has marked only the window
-- itself to be drawn until then. One of the pictures that the screen goes through stays without the
-- shadow, which then flickers while the pointer moves. Setting the zoom draws the whole screen once.
hl.on("window.open", function()
    hl.timer(function() hl.config({ cursor = { zoom_factor = hl.get_config("cursor.zoom_factor") } }) end,
        { timeout = 100, type = "oneshot" })
end)

-- Whether another window that floats lies over a laid out one at a place of the screen.
local function covered(window, place)
    if window.floating then return false end
    for _, other in ipairs(hl.get_workspace_windows(window.workspace.name)) do
        local x, y = place.x - other.at.x, place.y - other.at.y
        if other.floating and other.mapped and x >= 0 and y >= 0 and x < other.size.x and y < other.size.y then
            return true
        end
    end
    return false
end

-- A window that opens under the pointer is told of it when the pointer moves, and a click before that
-- goes to what was there. So the pointer is put where it is. With a window that floats between them, that
-- one would get the keyboard back where it follows the pointer.
hl.on("window.open", function(window)
    -- Where the keyboard follows the pointer, this would give it to a window that is to open without it.
    if windows.has_tag(window, windows.QUIET) then return end
    hl.timer(function()
        local place = hl.get_cursor_pos()
        if not window.mapped or not place then return end
        local x, y = place.x - window.at.x, place.y - window.at.y
        if x >= 0 and y >= 0 and x < window.size.x and y < window.size.y and not covered(window, place) then
            hl.dispatch(hl.dsp.cursor.move({ x = place.x, y = place.y }))
        end
    end, { timeout = 100, type = "oneshot" })
end)

-- A window over one that fills the screen loses the keyboard, and no other gets it, when Hyprland looks again at what
-- is under the pointer. That is when this file is read again, and when a notice or a hint comes or goes. It gets it
-- back here, after a while: a Qt program that has it again at once hears no key.
local in_use = hl.get_active_window()
hl.on("window.active", function(window) in_use = window or in_use end)
local function keep_keyboard()
    hl.timer(function()
        local here = hl.get_active_workspace()
        if in_use and in_use.mapped and not hl.get_active_window() and not mgem.desktop_used
            and not windows.keyboard_taken() and here and in_use.workspace and in_use.workspace.id == here.id then
            hl.dispatch(hl.dsp.focus({ window = in_use }))
        end
    end, { timeout = 250, type = "oneshot" })
end
-- "Hyprland --verify-config" comes here too and crashes on a timer. It has no windows.
if in_use then keep_keyboard() end
hl.on("layer.opened", keep_keyboard)

-- Hyprland leaves the keyboard with the desktop when a window is opened from there, and
-- still calls the window used before the active one. mgem-shell sets desktop_used, to the
-- name of the screen, or to false.
hl.on("window.open", function(window)
    if windows.has_tag(window, windows.QUIET) then return end
    if mgem.desktop_used or not hl.get_active_window() then hl.dispatch(hl.dsp.focus({ window = window })) end
end)

-- For the same reason a click in that window would leave the keyboard with the desktop. The
-- click goes on to the window, or to whatever is over it there.
for _, button in ipairs({ "mouse:272", "mouse:273", "mouse:274" }) do
    hl.bind(button, function()
        local window, place = hl.get_active_window(), hl.get_cursor_pos()
        if not mgem.desktop_used or not window or not place then return end
        local x, y = place.x - window.at.x, place.y - window.at.y
        if x >= 0 and y >= 0 and x < window.size.x and y < window.size.y then hl.dispatch(hl.dsp.focus({ window = window })) end
    end, { non_consuming = true })
end

-- A click in a menu of the bar gives the keyboard to the menu, and Hyprland leaves it with nobody when
-- the menu goes, while it still calls the window used before the active one. The sheet under an open menu
-- goes with it.
hl.on("layer.closed", function(layer)
    if layer.namespace ~= "mgem-sheet" then return keep_keyboard() end
    windows.when_free(function()
        local window = hl.get_active_window()
        if window and not mgem.desktop_used and not mgem.hiding.let_go() then
            hl.dispatch(hl.dsp.focus({ window = window }))
        end
    end)
end)

-- Has mgem-shell open the menus of the bar on the screen in use, or close the one that is open. None opens where it
-- would not be seen, over a window that fills the screen, or while something but the launcher has the keyboard alone,
-- such as the picture of the screen that a part is chosen from.
function mgem.menus()
    local monitor, workspace = hl.get_active_monitor(), hl.get_active_workspace()
    if not monitor or not workspace then return end
    local open, taken = false, false
    for _, layer in ipairs(hl.get_layers()) do
        open = open or layer.namespace == "mgem-sheet"
        taken = taken or layer.keyboard_interactivity == 1 and layer.namespace ~= "mgem-launcher"
    end
    if not open then
        if taken then return end
        for _, window in ipairs(hl.get_workspace_windows(workspace.name)) do
            if window.fullscreen == 2 then return end
        end
    end
    hl.dispatch(hl.dsp.event("mgem-menus " .. monitor.name))
end

hl.on("hyprland.start", function()
    hl.exec_cmd("dbus-update-activation-environment --systemd WAYLAND_DISPLAY DISPLAY XDG_CURRENT_DESKTOP "
        .. "XDG_SESSION_DESKTOP XDG_SESSION_TYPE HYPRLAND_INSTANCE_SIGNATURE QT_QPA_PLATFORMTHEME PINENTRY_BINARY "
        .. "&& systemctl --user start mgem-session.target "
        -- The programs that start at login.
        .. "&& systemctl --user start --no-block mgem-login-programs.service")
    hl.exec_cmd("mgem-shell")
    if usual_only then hl.exec_cmd("mgem-control --usual") end
end)

local own = (os.getenv("XDG_CONFIG_HOME") or os.getenv("HOME") .. "/.config") .. "/mgem/hyprland.lua"
local file, why, errno
if not usual_only then file, why, errno = io.open(own, "r") end
-- One that is there and cannot be read is a mistake too, as none of it is in use. 2 says that there is none.
local fine, problem = errno == nil or errno == 2, why
if file then
    file:close()
    local set = hl.monitor
    hl.monitor = function(rule)
        rules[rule.output or ""] = rule
        return set_screen(rule, set)
    end
    fine, problem = pcall(dofile, own)
    hl.monitor = set
    -- That file can have taken all keys away.
    keys.bind_way_back()
end
if #off > 0 then
    hl.on("monitor.removed", function() hl.timer(light_one, { timeout = 200, type = "oneshot" }) end)
    -- At the start no screen is known until then.
    if #hl.get_monitors() > 0 then switch_off() else hl.on("hyprland.start", switch_off) end
end
fit()
-- Hyprland keeps it, and mgem-shell tells of it.
if not fine then error(problem, 0) end
