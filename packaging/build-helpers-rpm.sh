#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Builds the mgem-helpers, mgem-prompt and homeport RPMs from the last commit; changes not committed are left out.
# Needs git, rpmbuild and Go, and no network.
#
#   packaging/build-helpers-rpm.sh [folder]     where the RPMs go, dist/ by default
set -euo pipefail

cd "$(dirname "$0")/.."
OUT="$(realpath -m "${1:-dist}")"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

git archive --format=tar.gz --output="$WORK/mgem-helpers.tar.gz" HEAD LICENSE helpers packaging/mgem-helpers.spec
git show HEAD:packaging/mgem-helpers.spec > "$WORK/mgem-helpers.spec"
SNAPSHOT="^$(git rev-list --count HEAD).g$(git rev-parse --short HEAD)"
rpmbuild -bb --quiet --define "_topdir $WORK" --define "_sourcedir $WORK" --define "snapshot $SNAPSHOT" \
    "$WORK/mgem-helpers.spec"
mkdir -p "$OUT"
find "$WORK/RPMS" -name '*.rpm' ! -name '*-debug*' -exec cp -t "$OUT" {} +
ls "$OUT"/mgem-helpers-*.rpm "$OUT"/mgem-prompt-*.rpm "$OUT"/homeport-*.rpm
