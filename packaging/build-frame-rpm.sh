#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Builds the mgem-frame RPM from the last commit; changes not committed are left out.
# Needs git, rpmbuild and the headers of the Hyprland it is for.
#
#   packaging/build-frame-rpm.sh [folder]     where the RPM goes, dist/ by default
set -euo pipefail

cd "$(dirname "$0")/.."
OUT="$(realpath -m "${1:-dist}")"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

git archive --format=tar.gz --output="$WORK/mgem-frame.tar.gz" HEAD LICENSE frame
git show HEAD:packaging/mgem-frame.spec > "$WORK/mgem-frame.spec"
SNAPSHOT="^$(git rev-list --count HEAD).g$(git rev-parse --short HEAD)"
rpmbuild -bb --quiet --define "_topdir $WORK" --define "_sourcedir $WORK" --define "snapshot $SNAPSHOT" \
    "$WORK/mgem-frame.spec"
mkdir -p "$OUT"
cp "$WORK"/RPMS/*/mgem-frame-*.rpm "$OUT/"
ls "$OUT"/mgem-frame-*.rpm
