#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks that every test script stops, before it does anything, where it is not in a container that is thrown away:
# in a toolbox, and in a container that nothing has said that of. Runs as the root of a container:
#   dev root /mgem/tests/container_check.sh
set -uo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/container.sh" || exit 2
[ "$(id -u)" = 0 ] || { echo "This is for the root of a container." >&2; exit 2; }
failed=0
cd "$(dirname "$0")/.." || exit 2

# The scripts that go on in place of stopping. Each gets a few seconds and no home folder of anyone's.
going_on() {
    for script in tests/*.sh terminal/tests/*.sh $(grep -l 'container\.sh\|containerenv' tests/*.py); do
        case "$script" in
            tests/container_check.sh | tests/bash_prompt_containers.py) continue ;;
            *.py) run=python3 ;;
            *) run=bash ;;
        esac
        # By what it says: many end with 2 also without a check, where no part is named.
        said="$(HOME="$(mktemp -d)" timeout 5 "$run" "$script" 2>&1 < /dev/null > /dev/null)"
        [[ "$said" == *"$(sed -n 's/.*echo "\(This runs only[^"]*\)".*/\1/p' tests/container.sh)"* ]] || echo -n "$script "
    done
}
check() {
    if [ -z "$2" ]; then echo "PASS $1"; else echo "FAIL $1: $2"; failed=1; fi
}
check "a container that is not said to be thrown away stops them" "$(THROWAWAY_CONTAINER='' going_on)"
touch /run/.toolboxenv
check "a toolbox stops them" "$(going_on)"
rm /run/.toolboxenv
exit "$failed"
