-- SPDX-License-Identifier: GPL-3.0-or-later
--
-- Hyprland's settings for the login screen. There are no programs but the window, which locks the screen as the lock
-- screen does. "start" has Hyprland check this file first.

-- These two come before anything that can fail. With an error and no key bound, Hyprland gives keys of its own, which
-- start a terminal. So there is one, on a key that no keyboard has, and it does nothing.
hl.bind("SUPER + CTRL + ALT + SHIFT + XF86Launch9", function() end)
hl.on("hyprland.start", function() hl.exec_cmd("/usr/share/mgem/greeter/window") end)

-- The keyboard of the computer, where localectl writes it. A second try after a crash goes without.
local keyboard = {}
local file = os.getenv("MGEM_GREETER_PLAIN") ~= "1" and io.open("/etc/vconsole.conf")
if file then
    for line in file:lines() do
        local name, value = line:match("^%s*XKB(%u+)%s*=%s*[\"']?([%w_,:()+-]*)[\"']?%s*$")
        if name then keyboard[name] = value end
    end
    file:close()
end

hl.monitor({ output = "", mode = "preferred", position = "auto", scale = "auto" })
hl.config({
    input = {
        kb_layout = keyboard.LAYOUT or "us",
        kb_variant = keyboard.VARIANT or "",
        kb_options = keyboard.OPTIONS or "",
    },
    misc = {
        disable_hyprland_logo = true,
        disable_splash_rendering = true,
        disable_watchdog_warning = true,
        disable_xdg_env_checks = true,
        force_default_wallpaper = 0,
        -- Black, as apps/greeter.qml is until it knows whose colours to have.
        background_color = "rgb(000000)",
        -- A new window takes over from one that has crashed. What Hyprland says about a lock without a window comes
        -- in between, unless the screen was locked less than this many milliseconds before, which is the most there is.
        allow_session_lock_restore = true,
        lockdead_screen_delay = 5000,
    },
    xwayland = { enabled = false },
    animations = { enabled = false },
    ecosystem = { no_update_news = true, no_donation_nag = true },
})
