#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Builds libghostty-vt, with the patches beside this, from what fetch.sh fetched. Needs no network:
#   terminal/library/build.sh FETCHED OUT [ReleaseSafe|ReleaseFast]
# ReleaseSafe, the usual one, ends the program at a fault in the library where ReleaseFast would go on with
# damaged memory: what the library reads comes from outside.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
fetched="$(realpath "${1:?where is what was fetched?}")" out="$(realpath -m "${2:?where to?}")" kind="${3:-ReleaseSafe}"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

grep -v '^#' "$here/pin" | while read -r sum processor address; do
    [ "$processor" = any ] || [ "$processor" = "$(uname -m)" ] || continue
    sha256sum --quiet --check <<< "$sum  $fetched/${address##*/}"
    tar --extract --file "$fetched/${address##*/}" --directory "$work"
done
cd "$work"/libghostty-vt-*[0-9]
for patch in "$here"/patches/*.patch; do
    git apply "$patch" || { echo "${patch##*/} does not fit this release; it says when it can go" >&2; exit 1; }
done
ZIG_GLOBAL_CACHE_DIR="$work/cache" "$work"/zig-*/zig build --prefix "$out" \
    --system "$(echo "$work"/libghostty-vt-*-deps)" \
    -Doptimize="$kind" -Dcpu=baseline -Dstrip=true

# The licences of all that is in the library now, for whoever hands it on.
rm -rf "$out/licenses"
cd "$work"
find libghostty-vt-*[0-9]/LICENSE libghostty-vt-*[0-9]/pkg/simdutf libghostty-vt-*-deps zig-*/LICENSE \
    -type f -iname 'LICENSE*' -exec install -D -m 0644 {} "$out/licenses/{}" \;
