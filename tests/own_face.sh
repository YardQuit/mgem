# SPDX-License-Identifier: GPL-3.0-or-later
#
# For the tests of the login screen and the lock screen, which read this file: gives the account in use a picture, all in
# a purple that nothing else has.
. "$(dirname "${BASH_SOURCE[0]}")/container.sh" || exit 2
echo '<svg xmlns="http://www.w3.org/2000/svg" width="9" height="9"><rect width="9" height="9" fill="#ff00ff"/></svg>' > /tmp/face.svg
python3 -I /mgem/qml/Mgem/Pictures/read.py --face file:///tmp/face.svg /tmp/face.png 0 0 1
keep-face /tmp/face.png "$(id -un)"
# Says whether a picture of the screen has it, "yes" or "small", or "no".
own_face() {
    python3 -I - "$1" <<'PY'
import sys, gi
gi.require_version("GdkPixbuf", "2.0")
from gi.repository import GdkPixbuf
screen = GdkPixbuf.Pixbuf.new_from_file(sys.argv[1])
data, wide, each = screen.get_pixels(), screen.get_rowstride(), screen.get_n_channels()
found = sum(data[at:at + 3] == b"\xff\0\xff" for y in range(screen.get_height()) for at in range(y * wide, y * wide + screen.get_width() * each, each))
print("yes" if found > 8000 else "small" if found > 700 else "no")
PY
}
