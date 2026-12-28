#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Starts a program without what MGEM has set for itself: start.sh PROGRAM [ARGUMENT...]
# A URI between two bytes 1 in an argument becomes the path of that file, whatever bytes its name has. One that
# has no path here, such as in the trash, stays a URI.
words=()
for word; do
    if [[ "$word" == *$'\x01'*$'\x01'* ]]; then
        before="${word%%$'\x01'*}" rest="${word#*$'\x01'}"
        uri="${rest%%$'\x01'*}" after="${rest#*$'\x01'}"
        if [[ "$uri" == file:///* ]]; then
            path="${uri#file://}" path="${path//\\/\\\\}"
            printf -v path '%b' "${path//%/\\x}"
        else
            path="$(env -u LANGUAGE LC_ALL=C.UTF-8 gio info --attributes=standard::type "$uri" 2> /dev/null | sed -n 's/^local path: //p')"
            [ -e "$path" ] || path="$uri"
        fi
        word="$before$path$after"
    fi
    words+=("$word")
done
rest="${QML_IMPORT_PATH#/usr/share/mgem/qml}"
rest="${rest#:}"
if [ -n "$rest" ]; then export QML_IMPORT_PATH="$rest"; else unset QML_IMPORT_PATH; fi
unset QS_DISABLE_CRASH_HANDLER QS_DISABLE_FILE_WATCHER MGEM_SHELL_PLAIN
# mgem-shell leaves nothing on the disk when it crashes; for others that is not to change.
ulimit -S -c "$(ulimit -H -c)"
exec "${words[@]}"
