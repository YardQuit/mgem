#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Writes the icons of MGEM's programs that Adwaita lacks, for desktops other than MGEM. They have
# names of our own, since other packages can have the general ones. They come from Drawings.js;
# run this again after a change there. Needs Qt's "qml" program.
#
#   packaging/draw-icons.sh [folder]     where they go, applications/icons by default
set -euo pipefail
cd "$(dirname "$0")/.."
OUT="$(realpath -m "${1:-applications/icons}")"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

cat > "$WORK/draw.qml" <<QML
import QtQml
import "file://$PWD/qml/Mgem/Toolkit/Drawings.js" as Drawings
QtObject {
    Component.onCompleted: {
        console.info(Drawings.svg(Qt.application.arguments.slice(-1)[0], 48, 1, "",
            { ink: "#000000", paper: "#ffffff", accent: "#35a152", onaccent: "#000000" }));
        Qt.quit();
    }
}
QML
export LC_ALL=C.UTF-8 QT_QPA_PLATFORM=offscreen QT_MESSAGE_PATTERN='%{message}' QT_FORCE_STDERR_LOGGING=1
mkdir -p "$OUT"
for name in mgem-bluetooth mgem-firewall mgem-layout mgem-notices mgem-picker mgem-screenshot mgem-ssh mgem-users; do
    picture="$(timeout 10 qml-qt6 "$WORK/draw.qml" -- "$name" 2>&1)" || true
    [[ $picture == "<svg "*"</svg>" ]] || { echo "$name: $picture" >&2; exit 1; }
    printf '<!-- SPDX-License-Identifier: GPL-3.0-or-later. Written by packaging/draw-icons.sh. -->\n%s\n' "$picture" > "$OUT/$name.svg"
done
