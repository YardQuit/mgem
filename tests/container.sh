# shellcheck shell=bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Sourced first by every test script. The tests change settings, keys and files of whoever runs them. Toolbox and
# Distrobox make containers too, with the person's own home folder in them, so it takes more than being in a
# container: what starts one that is thrown away says so with THROWAWAY_CONTAINER=1.
if [ ! -e /run/.containerenv ] || [ -e /run/.toolboxenv ] || [ "${THROWAWAY_CONTAINER:-}" != 1 ]; then
    echo "This runs only in a container that is thrown away, which says so with THROWAWAY_CONTAINER=1." >&2
    exit 2
fi
