-- SPDX-License-Identifier: GPL-3.0-or-later
--
-- Hyprland's settings for the login screen. There are no keys and no programs but the window, which locks the
-- screen as the lock screen does.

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
        -- Green, as in apps/greeter.qml, until the window is there.
        background_color = "rgb(4fc36b)",
        -- A new window takes over from one that has crashed, and nothing is said in between.
        allow_session_lock_restore = true,
        lockdead_screen_delay = 0,
    },
    xwayland = { enabled = false },
    animations = { enabled = false },
    ecosystem = { no_update_news = true, no_donation_nag = true },
})
hl.on("hyprland.start", function() hl.exec_cmd("/usr/share/mgem/greeter/mgem-greeter-window") end)
