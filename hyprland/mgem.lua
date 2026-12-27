-- SPDX-License-Identifier: GPL-3.0-or-later
--
-- Hyprland as MGEM runs it. mgem-session loads this file and leaves
-- ~/.config/hypr alone, so a Hyprland session of your own stays as it is.
-- Settings of your own go in ~/.config/mgem/hyprland.lua, which is read last.
--
-- The global `mgem` has the modes: mgem.set("grid"), mgem.next() and what else is in
-- modes.lua. A key of your own can use it.

-- mgem-shell keeps the look in this file, made from MGEM's settings. These are the
-- usual values, for a first start.
local look = {
    ink = "000000", desk = "4fc36b", dim = "767676", frame = "ff5a1f",
    corners = 9, gap = 10, shadow = 22,
    strip_titles = true, grid_titles = true, active_frame = true, frame_width = 3,
    click_focus = false, dim_others = 0,
    pointer_speed = 0, pointer_acceleration = true, left_handed = false,
    hide_pointer = 0, hide_pointer_typing = false, mouse_natural = false,
    pad_natural = true, pad_tap = true, pad_drag = true, pad_drag_lock = false, pad_off_typing = true,
    repeat_delay = 600, repeat_rate = 25,
    layouts = "us", variants = "", key_options = "",
}
local state = (os.getenv("XDG_STATE_HOME") or os.getenv("HOME") .. "/.local/state") .. "/mgem"
local found, saved = pcall(dofile, state .. "/hyprland-look.lua")
if found and type(saved) == "table" then
    for name, value in pairs(saved) do look[name] = value end
end
local ink = "rgb(" .. look.ink .. ")"

hl.monitor({ output = "", mode = "preferred", position = "auto", scale = "auto" })

-- The screens that have been set up in the Control Panel.
local off = {}
local known, screens = pcall(dofile, state .. "/hyprland-screens.lua")
if known and type(screens) == "table" then
    for _, screen in ipairs(screens) do
        hl.monitor(screen)
        if screen.disabled then off[#off + 1] = screen end
    end
end

-- With the last screen gone, those that were switched off come on again: a laptop's own,
-- say, when the big one is pulled out.
local function light_one()
    for _, monitor in ipairs(hl.get_monitors()) do
        if monitor.name ~= "FALLBACK" then return end
    end
    for _, screen in ipairs(off) do
        screen.disabled = false
        hl.monitor(screen)
    end
end
if #off > 0 then
    hl.on("monitor.removed", function() hl.timer(light_one, { timeout = 200, type = "oneshot" }) end)
    hl.on("hyprland.start", light_one)
end

hl.env("XDG_CURRENT_DESKTOP", "MGEM:Hyprland")
hl.env("XDG_SESSION_DESKTOP", "MGEM")
hl.env("QT_QPA_PLATFORM", "wayland;xcb")
hl.env("KITTY_CONFIG_DIRECTORY", state .. "/kitty") -- mgem-shell writes it; it reads your own too
hl.env("QT_QPA_PLATFORMTHEME", "gtk3") -- colours and font as in GTK
hl.env("XCURSOR_SIZE", "24")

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
        dim_inactive = look.dim_others > 0,
        dim_strength = look.dim_others / 100,
        shadow = {
            enabled = look.shadow > 0,
            range = 40,
            render_power = 3,
            color = string.format("rgba(000000%02x)", math.floor(look.shadow * 2.55 + 0.5)),
            offset = { 0, 14 },
        },
        blur = { enabled = false },
    },
    animations = { enabled = false },
    dwindle = { preserve_split = true },
    misc = {
        force_default_wallpaper = 0,
        disable_hyprland_logo = true,
        disable_splash_rendering = true,
        background_color = "rgb(" .. look.desk .. ")",
        disable_xdg_env_checks = true, -- the desktop's name above is meant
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

-- MGEM's own windows draw their outer line themselves.
hl.window_rule({ name = "own-line", match = { class = "^mgem-.*" }, border_size = 0 })

-- Accessories float in every mode, as dialogs do.
hl.window_rule({ name = "accessories", match = { class = "^mgem-(bluetooth|control|drives|firewall|network|shell|ssh|users)$" }, float = true, tag = "+mgem-small" })

mgem = dofile("/usr/share/mgem/hypr/modes.lua")
mgem.start(state .. "/modes.json", look)

local super = "SUPER + "
hl.bind(super .. "Return", hl.dsp.exec_cmd("kitty"))
hl.bind(super .. "Space", hl.dsp.exec_cmd("mgem launch"))
hl.bind(super .. "A", hl.dsp.exec_cmd("mgem-programs"))
hl.bind(super .. "F", hl.dsp.exec_cmd("mgem-files"))
hl.bind(super .. "C", hl.dsp.exec_cmd("mgem-control"))
hl.bind(super .. "D", hl.dsp.exec_cmd("mgem-demo"))
hl.bind(super .. "Q", hl.dsp.window.close())
hl.bind(super .. "SHIFT + E", hl.dsp.exit())
hl.bind(super .. "M", function() mgem.next() end)
hl.bind(super .. "B", hl.dsp.exec_cmd("mgem titles"))
local steps = { left = { -40, 0 }, right = { 40, 0 }, up = { 0, -40 }, down = { 0, 40 } }
for side, step in pairs(steps) do
    hl.bind(super .. side, hl.dsp.focus({ direction = side }))
    hl.bind(super .. "SHIFT + " .. side, hl.dsp.window.move({ direction = side }))
    hl.bind(super .. "CTRL + " .. side, hl.dsp.window.resize({ x = step[1], y = step[2], relative = true }),
        { repeating = true })
end
for workspace = 1, 9 do
    hl.bind(super .. workspace, hl.dsp.focus({ workspace = workspace }))
    hl.bind(super .. "SHIFT + " .. workspace, hl.dsp.window.move({ workspace = workspace }))
end
-- On a locked screen too: it brings back a lock screen that has gone.
hl.bind(super .. "Escape", hl.dsp.exec_cmd("mgem-lock"), { locked = true })
-- The keys for sound and brightness work on a locked screen too.
local function own_key(key, command, repeating)
    hl.bind("XF86" .. key, hl.dsp.exec_cmd(command), { locked = true, repeating = repeating })
end
local output, input = "@DEFAULT_AUDIO_SINK@", "@DEFAULT_AUDIO_SOURCE@"
own_key("AudioRaiseVolume", "wpctl set-mute " .. output .. " 0; wpctl set-volume -l 1 " .. output .. " 5%+", true)
own_key("AudioLowerVolume", "wpctl set-volume " .. output .. " 5%-", true)
own_key("AudioMute", "wpctl set-mute " .. output .. " toggle", false)
-- Nobody opens the microphone of a locked computer.
own_key("AudioMicMute", "wpctl set-mute " .. input .. ' $(hyprctl -j locked | grep -q true && echo 1 || echo toggle)', false)
-- Even steps for the eye. The lowest is very dim, but not off.
own_key("MonBrightnessUp", "brightnessctl --class=backlight --exponent=4 --min-value=2 set 5%+", true)
own_key("MonBrightnessDown", "brightnessctl --class=backlight --exponent=4 --min-value=2 set 5%-", true)
-- What it does is set in the Control Panel. Without that logind sees to it, and this does nothing.
own_key("PowerOff", "quickshell ipc --path /usr/share/mgem/apps/shell.qml call power key", false)

hl.bind(super .. "mouse:272", hl.dsp.window.drag(), { mouse = true })
hl.bind(super .. "mouse:273", hl.dsp.window.resize(), { mouse = true })

-- Hyprland leaves the keyboard with the desktop when a window is opened from there, and
-- still calls the window used before the active one. mgem-shell sets desktop_used.
hl.on("window.open", function(window)
    if mgem.desktop_used or not hl.get_active_window() then hl.dispatch(hl.dsp.focus({ window = window })) end
end)

hl.on("hyprland.start", function()
    hl.exec_cmd("dbus-update-activation-environment --systemd WAYLAND_DISPLAY DISPLAY XDG_CURRENT_DESKTOP "
        .. "XDG_SESSION_DESKTOP HYPRLAND_INSTANCE_SIGNATURE && systemctl --user start hyprland-session.target")
    hl.exec_cmd("mgem-shell")
end)

local own = (os.getenv("XDG_CONFIG_HOME") or os.getenv("HOME") .. "/.config") .. "/mgem/hyprland.lua"
local file = io.open(own, "r")
if file then
    file:close()
    dofile(own)
end
