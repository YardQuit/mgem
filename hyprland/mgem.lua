-- SPDX-License-Identifier: GPL-3.0-or-later
--
-- Hyprland as MGEM runs it. mgem-session loads this file and leaves
-- ~/.config/hypr alone, so a Hyprland session of your own stays as it is.
-- Settings of your own go in ~/.config/mgem/hyprland.lua, which is read last.
--
-- Until windows can be switched between modes, each of the first three
-- workspaces has one: 1 is Desktop, 2 is Strip and 3 is Grid.

-- mgem-shell keeps the look in this file, made from MGEM's settings. These are the
-- usual values, for a first start.
local look = { ink = "000000", desk = "4fc36b", corners = 9, gap = 10, shadow = 22 }
local state = (os.getenv("XDG_STATE_HOME") or os.getenv("HOME") .. "/.local/state") .. "/mgem"
local found, saved = pcall(dofile, state .. "/hyprland-look.lua")
if found and type(saved) == "table" then
    for name, value in pairs(saved) do look[name] = value end
end
local ink = "rgb(" .. look.ink .. ")"

hl.monitor({ output = "", mode = "preferred", position = "auto", scale = "auto" })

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
    },
    ecosystem = { no_update_news = true, no_donation_nag = true },
    input = { touchpad = { natural_scroll = true } },
})

-- Nothing is laid out on 1, but Hyprland gives a new window the size its layout
-- expects, before it knows that the window floats. "scrolling" expects none, so
-- the window opens at its own size.
hl.workspace_rule({ workspace = "1", layout = "scrolling", default = true, persistent = true })
hl.workspace_rule({ workspace = "2", layout = "scrolling", persistent = true })
hl.workspace_rule({ workspace = "3", layout = "dwindle", persistent = true })
hl.window_rule({ name = "desktop-mode", match = { workspace = "1" }, float = true })

-- MGEM's own windows draw their outer line themselves.
hl.window_rule({ name = "own-line", match = { class = "^mgem-.*" }, border_size = 0 })

-- Small windows float in every mode.
hl.window_rule({ name = "accessories", match = { class = "^mgem-control$" }, float = true })

local super = "SUPER + "
hl.bind(super .. "Return", hl.dsp.exec_cmd("kitty"))
hl.bind(super .. "F", hl.dsp.exec_cmd("mgem-files"))
hl.bind(super .. "C", hl.dsp.exec_cmd("mgem-control"))
hl.bind(super .. "D", hl.dsp.exec_cmd("mgem-demo"))
hl.bind(super .. "Q", hl.dsp.window.close())
hl.bind(super .. "SHIFT + E", hl.dsp.exit())
for _, side in ipairs({ "left", "right", "up", "down" }) do
    hl.bind(super .. side, hl.dsp.focus({ direction = side }))
end
for workspace = 1, 3 do
    hl.bind(super .. workspace, hl.dsp.focus({ workspace = workspace }))
    hl.bind(super .. "SHIFT + " .. workspace, hl.dsp.window.move({ workspace = workspace }))
end
hl.bind(super .. "mouse:272", hl.dsp.window.drag(), { mouse = true })
hl.bind(super .. "mouse:273", hl.dsp.window.resize(), { mouse = true })

hl.on("hyprland.start", function()
    hl.exec_cmd("dbus-update-activation-environment --systemd WAYLAND_DISPLAY DISPLAY XDG_CURRENT_DESKTOP "
        .. "XDG_SESSION_DESKTOP HYPRLAND_INSTANCE_SIGNATURE && systemctl --user start hyprland-session.target")
    hl.exec_cmd("mgem-shell")
    -- Until there are desktop icons to open it from.
    hl.exec_cmd("mgem-files")
end)

local own = (os.getenv("XDG_CONFIG_HOME") or os.getenv("HOME") .. "/.config") .. "/mgem/hyprland.lua"
local file = io.open(own, "r")
if file then
    file:close()
    dofile(own)
end
