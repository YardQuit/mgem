#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Builds the mgem-terminal RPM from the last commit; changes not committed are left out.
# Needs git and rpmbuild, curl and the network for what is not fetched yet, and what the spec asks for.
#
#   packaging/build-terminal-rpm.sh [folder]            where the RPM goes, dist/ by default
#   packaging/build-terminal-rpm.sh --source [folder]   only the source RPM, for Copr to build
# FETCHED is a folder that keeps the library and its compiler for the next time.
set -euo pipefail

cd "$(dirname "$0")/.."
KIND=-bb PROCESSORS="$(uname -m)"
if [ "${1:-}" = --source ]; then
    KIND=-bs PROCESSORS=all
    shift
fi
OUT="$(realpath -m "${1:-dist}")"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

terminal/library/fetch.sh "${FETCHED:-$WORK/fetched}" "$PROCESSORS"
mkdir "$WORK/sources"
cp "${FETCHED:-$WORK/fetched}"/*.tar.* "$WORK/sources/"
git archive --format=tar.gz --output="$WORK/sources/mgem-terminal.tar.gz" HEAD LICENSE terminal
git show HEAD:packaging/mgem-terminal.spec > "$WORK/mgem-terminal.spec"
SNAPSHOT="^$(git rev-list --count HEAD).g$(git rev-parse --short HEAD)"
# A source RPM is made of the sources for every processor, a binary one needs those for its own.
rpmbuild "$KIND" --quiet --define "_topdir $WORK" --define "_sourcedir $WORK/sources" \
    --define "snapshot $SNAPSHOT" "$WORK/mgem-terminal.spec"
mkdir -p "$OUT"
find "$WORK/RPMS" "$WORK/SRPMS" -name '*.rpm' ! -name '*-debug*' -exec cp -t "$OUT" {} + 2> /dev/null || true
ls "$OUT"/mgem-terminal-*.rpm
