#!/usr/bin/python3 -I
# SPDX-License-Identifier: GPL-3.0-or-later
"""Checks which screens hyprland/mgem.lua leaves on, with a made-up Hyprland and made-up screens.

The screens of a test session have no descriptions, by which a person's own rules often name them. The file is run
as it is, by Lua's own library. Needs no screen: "dev run tests/which_screens.py".
"""
import ctypes
import ctypes.util
import os
import sys
import tempfile
from pathlib import Path

SOURCE = Path(__file__).resolve().parent.parent / "hyprland/mgem.lua"

# Everything that the file asks of Hyprland and that is not about screens does nothing.
MADE_UP = """
local nothing = setmetatable({}, { __index = function(self) return self end, __call = function(self) return self end })
local started, set, real = {}, {}, dofile
local screens = { %(screens)s }
hl = setmetatable({
    get_monitors = function() return %(known)s and screens or {} end,
    get_config = function() end, get_active_window = function() end, get_layers = function() return {} end,
    monitor = function(rule) set[rule.output or ""] = rule end,
    on = function(event, action) if event == "hyprland.start" then started[#started + 1] = action end end,
}, { __index = nothing })
dofile = function(path)
    if path:find("/usr/share", 1, true) then return nothing end
    return real(path)
end
real("%(source)s")
hl.get_monitors = function() return screens end
for _, action in ipairs(started) do action() end
-- Hyprland takes the rule for the name of a screen, then for its description, then the one for all.
result = ""
for _, screen in ipairs(screens) do
    local rule = set[screen.name] or set["desc:" .. screen.description] or set[""] or {}
    if not rule.disabled then result = result .. screen.name .. " " end
end
"""


def left_on(own, known):
    """Returns the screens that stay on with this in a person's own file, when Hyprland starts or has started."""
    lua = ctypes.CDLL(ctypes.util.find_library("lua") or "liblua-5.5.so")
    lua.luaL_newstate.restype = ctypes.c_void_p
    lua.luaL_openselectedlibs.argtypes = [ctypes.c_void_p, ctypes.c_int, ctypes.c_int]
    lua.luaL_loadstring.argtypes = [ctypes.c_void_p, ctypes.c_char_p]
    lua.lua_pcallk.argtypes = [ctypes.c_void_p] + [ctypes.c_int] * 3 + [ctypes.c_ssize_t, ctypes.c_void_p]
    lua.lua_getglobal.argtypes = [ctypes.c_void_p, ctypes.c_char_p]
    lua.lua_tolstring.restype = ctypes.c_char_p
    lua.lua_tolstring.argtypes = [ctypes.c_void_p, ctypes.c_int, ctypes.c_void_p]
    with tempfile.TemporaryDirectory() as home:
        os.environ.update(HOME=home, XDG_CONFIG_HOME=home, XDG_STATE_HOME=home)
        os.environ.pop("MGEM_USUAL", None)
        (Path(home) / "mgem").mkdir()
        (Path(home) / "mgem/hyprland.lua").write_text(own)
        state = lua.luaL_newstate()
        lua.luaL_openselectedlibs(state, -1, 0)
        screens = ", ".join(f'{{ name = "{name}", description = "{says}" }}'
                            for name, says in (("eDP-1", "Panel of a laptop"), ("DP-3", "Dell 27 inches")))
        chunk = MADE_UP % {"screens": screens, "known": str(known).lower(), "source": SOURCE}
        if lua.luaL_loadstring(state, chunk.encode()) or lua.lua_pcallk(state, 0, 0, 0, 0, None):
            return "error: " + lua.lua_tolstring(state, -1, None).decode()
        lua.lua_getglobal(state, b"result")
        return lua.lua_tolstring(state, -1, None).decode().strip()


def main():
    """Runs the checks."""
    off = 'hl.monitor({ output = "%s", disabled = true }) '
    others = off % ""
    failed = False
    for name, own, wanted in (
            ("nothing said", "", "eDP-1 DP-3"),
            ("all off but the one of a name", others + 'hl.monitor({ output = "DP-3" })', "DP-3"),
            ("all off but the one of a description", others + 'hl.monitor({ output = "desc:Dell 27 inches" })', "DP-3"),
            ("the same in the other order", 'hl.monitor({ output = "desc:Dell 27 inches" })' + others, "DP-3"),
            ("one off by its description", off % "desc:Dell 27 inches", "eDP-1"),
            ("each off by itself", off % "eDP-1" + off % "desc:Dell 27 inches", "DP-3"),
            ("all off", others, "eDP-1 DP-3")):
        for known in (False, True):
            found = left_on(own, known)
            if found == wanted:
                print(f"PASS {name}")
            else:
                print(f"FAIL {name}: {found}, not {wanted}")
                failed = True
    sys.exit(failed)


main()
