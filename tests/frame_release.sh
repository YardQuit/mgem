#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks that mgem-frame gets a higher number when only the build of mgem-hyprland is new, and asks for that build:
# otherwise dnf would skip the update. The headers are made-up packages, so it runs only in a container that is
# thrown away: "dev root /mgem/tests/frame_release.sh".
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1
. "$(dirname "${BASH_SOURCE[0]}")/container.sh" || exit 2
[ "$(id -u)" = 0 ] || { echo "This runs only as the root of a container." >&2; exit 2; }
failed=0
check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: $2, not $3"; failed=1; fi
}
printf '%s\n' 'Name: mgem-hyprland-devel' 'Version: %{made_version}' 'Release: %{made_release}%{?dist}' 'Summary: made up' \
    'License: MIT' 'BuildArch: noarch' '%description' 'Made up.' '%files' > /tmp/made.spec
# Prints a query about mgem-frame when it is built with this version and release of the headers.
built_with() {
    rpmbuild -bb --quiet --define "_rpmdir /tmp/made" --define "made_version $1" --define "made_release $2" /tmp/made.spec
    rpm -U --force --oldpackage --nosignature "/tmp/made/noarch/mgem-hyprland-devel-$1-$2"*.rpm
    rpmspec -q --define "snapshot ^7.gabc" "${@:3}" packaging/mgem-frame.spec
}
newer() { rpm --eval "%{lua:print(rpm.vercmp('$2', '$1'))}"; }
number() { built_with "$1" "$2" --qf '%{EVR}'; }

first="$(number 0.57.2 1)"
check "a second build of the same Hyprland" "$(newer "$first" "$(number 0.57.2 2)")" 1
check "a tenth" "$(newer "$(number 0.57.2 9)" "$(number 0.57.2 10)")" 1
check "a new Hyprland, whose builds begin at 1 again" "$(newer "$(number 0.57.2 3)" "$(number 0.58.0 1)")" 1
check "the plugin asks for the build it was made with" \
    "$(built_with 0.57.2 2 --requires | grep hyprland | tr -d ' ')" "mgem-hyprland(x86-64)=0.57.2-2$(rpm --eval '%{?dist}')"
exit "$failed"
