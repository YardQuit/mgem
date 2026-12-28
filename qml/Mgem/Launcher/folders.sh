# SPDX-License-Identifier: GPL-3.0-or-later
#
# Sets "folders" to the folders that programs and kinds of files are described in, the person's own first. For other
# scripts to read with "source".
IFS=: read -ra folders <<< "${XDG_DATA_HOME:-$HOME/.local/share}:${XDG_DATA_DIRS:-/usr/local/share:/usr/share}"
