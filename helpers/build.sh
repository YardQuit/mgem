#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Builds MGEM's helper programs, with no network and nothing from outside Go's own library.
# The same source and the same Go give the same bytes.
#
#   helpers/build.sh FOLDER     where the programs go
set -euo pipefail

OUT="$(realpath -m "${1:?the folder for the programs}")"
cd "$(dirname "$0")"
SCRATCH="$(mktemp -d)"
trap 'rm -rf "$SCRATCH"' EXIT

# What a person has set for Go does not count, and no other Go or module is fetched.
export GOENV=off GOWORK=off GOTOOLCHAIN=local GOPROXY=off GOSUMDB=off GOFLAGS=-mod=readonly CGO_ENABLED=0
# Go keeps counts of its own use. Its setting is made here, so that a person's is left alone.
export XDG_CONFIG_HOME="$SCRATCH" GOCACHE="${GOCACHE:-$SCRATCH/cache}"
go telemetry off

mkdir -p "$OUT"
# Each program from its folder in cmd, position independent and with its addresses filled in at the start.
go build -trimpath -buildvcs=false -buildmode=pie -ldflags=-bindnow -o "$OUT/" ./cmd/...
# mgem-prompt is also run in containers of other systems, from the computer's own files, so it needs nothing there.
go build -trimpath -buildvcs=false -o "$OUT/" ./cmd/mgem-prompt
