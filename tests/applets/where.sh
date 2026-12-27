#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Prints where the made-up applet is in the bar, from its green: the middle, and how wide it is.
#   where.sh X WIDTH    looks from X on
grim -g "$1,14 $2x1" -t ppm - | python3 -I -c '
import sys
start, width = int(sys.argv[1]), int(sys.argv[2])
data = sys.stdin.buffer.read()[-width * 3:]
green = [i for i in range(width) if data[3 * i + 1] > max(data[3 * i], data[3 * i + 2]) + 40]
print(start + green[len(green) // 2] if green else 0, len(green))' "$1" "$2"
