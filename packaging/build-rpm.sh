#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Builds the mgem RPM from the last commit; changes not committed are left out.
# Needs git and rpmbuild.
#
#   packaging/build-rpm.sh [folder]     where the RPM goes, dist/ by default
set -euo pipefail

cd "$(dirname "$0")/.."
OUT="$(realpath -m "${1:-dist}")"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

git archive --format=tar.gz --output="$WORK/mgem.tar.gz" HEAD
git show HEAD:packaging/mgem.spec > "$WORK/mgem.spec"
COUNT="$(git rev-list --count HEAD)"
COMMIT="$(git rev-parse --short HEAD)"
# The date of the commit, so that the same commit gives the same package.
DATE="$(git show -s --format=%cs HEAD)"
rpmbuild -bb --quiet --define "_topdir $WORK" --define "_sourcedir $WORK" --define "snapshot ^$COUNT.g$COMMIT" \
    --define "build_number $COUNT" --define "build_commit $COMMIT" --define "build_date $DATE" "$WORK/mgem.spec"
mkdir -p "$OUT"
cp "$WORK"/RPMS/noarch/mgem-*.rpm "$OUT/"
ls "$OUT"/mgem-*.rpm
