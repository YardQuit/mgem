-- SPDX-License-Identifier: GPL-3.0-or-later
-- Read by Hyprland in strip_splits.sh: mgem-frame has only what it had before windows of a strip could stand above each
-- other, lay_strip(widths, seen, stay), where `widths` has the parts of the screen by the addresses of windows.
local frame = hl.plugin.mgem_frame
if not frame or not frame.arrange_strip then return end
local arrange = frame.arrange_strip
frame.arrange_strip = nil
frame.lay_strip = function(widths, seen, stay)
    local columns = {}
    for _, window in ipairs(hl.get_workspace_windows(hl.get_window("address:" .. seen).workspace)) do
        local at = window.layout and window.layout.column
        if at then
            local column = columns[at.index + 1] or {}
            columns[at.index + 1] = column
            column.width = widths[window.address] or column.width
            column[window.layout.index_in_column + 1] = { window.address }
        end
    end
    return arrange(columns, seen, stay)
end
