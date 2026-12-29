#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Fetches what "pin" names for this processor, or with "all" for every one, as a source package needs it. What is
# there with the right sum is left as it is:
#   terminal/library/fetch.sh FOLDER [all]
# The only step that needs the network.
set -euo pipefail
folder="${1:?which folder?}" wanted="${2:-$(uname -m)}"
mkdir -p "$folder"
grep -v '^#' "$(dirname "$0")/pin" | while read -r sum processor address; do
    [ "$processor" = any ] || [ "$wanted" = all ] || [ "$processor" = "$wanted" ] || continue
    file="$folder/${address##*/}"
    if ! sha256sum --status --check <<< "$sum  $file" 2> /dev/null; then
        curl --silent --show-error --fail --location --proto =https --retry 3 --output "$file.part" "$address"
        sha256sum --check <<< "$sum  $file.part" || { rm "$file.part"; exit 1; }
        mv "$file.part" "$file"
    fi
done
