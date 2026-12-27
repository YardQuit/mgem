#!/usr/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Starts a program without what MGEM has set for itself: start.sh PROGRAM [ARGUMENT...]
rest="${QML_IMPORT_PATH#/usr/share/mgem/qml}"
rest="${rest#:}"
if [ -n "$rest" ]; then export QML_IMPORT_PATH="$rest"; else unset QML_IMPORT_PATH; fi
unset QS_DISABLE_CRASH_HANDLER QS_DISABLE_FILE_WATCHER MGEM_SHELL_PLAIN
# mgem-shell leaves nothing on the disk when it crashes; for others that is not to change.
ulimit -S -c "$(ulimit -H -c)"
exec "$@"
