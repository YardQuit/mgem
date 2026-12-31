#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks how libexec/mgem-service puts an account in groups. It changes /etc/group, so it runs
# only as the root of a container that is thrown away.
set -uo pipefail
failed=0
. "$(dirname "${BASH_SOURCE[0]}")/container.sh" || exit 2
[ "$(id -u)" = 0 ] || { echo "This is for the root of a container." >&2; exit 2; }
service="$(dirname "$0")/../libexec/mgem-service"

check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: $2, not $3"; failed=1; fi
}
groups_of() { id -nG "$1" | tr ' ' '\n' | sort | paste -sd,; }

useradd -u 1234 anna; useradd -r helper
bash "$service" user-groups anna dialout
check "one is added" "$(groups_of anna)" anna,dialout
bash "$service" user-groups anna audio video
check "the others stay" "$(groups_of anna)" anna,audio,dialout,video

# A group that only the image has, in /usr/lib/group, and a last line without an end.
sed -i 's/^group:.*/group: files altfiles/' /etc/nsswitch.conf
getent() { case "$2" in far) echo "far:x:777:" ;; empower) echo "empower:x:958:" ;; *) command getent "$@" ;; esac; }
export -f getent
printf 'boss:x:10:\nnear:x:776:' >> /etc/group
bash "$service" user-groups anna far near
check "one that only the image has is copied" "$(grep -E '^(near|far):' /etc/group | paste -sd,)" near:x:776:anna,far:x:777:anna

python3 - <<'PY' &
import fcntl, time
with open("/etc/.pwd.lock", "a") as lock:
    fcntl.lockf(lock, fcntl.LOCK_EX)
    time.sleep(2)
PY
sleep 0.5; start=$SECONDS
bash "$service" user-groups anna audio
check "it waits for others that change accounts" "$((SECONDS - start >= 1)) $?" "1 0"

before="$(md5sum /etc/group)"
for wrong in "root audio" "helper audio" "nobody audio" "none audio" "--root audio" "anna wheel" "anna root" "anna empower" "anna boss" "anna none" \
        "anna audio,wheel" "anna 0" "anna audio wheel" "anna" "anna audio audio" \
        "anna adm audio cdrom dialout disk floppy games input kvm lock tape users video"; do
    # The words are apart.
    bash "$service" user-groups $wrong > /dev/null 2>&1
    check "refused: $wrong" "$?" 2
done
bash "$service" user-groups anna $'audio\nwheel' > /dev/null 2>&1
check "refused: a name of two lines" "$?" 2
check "and nothing is changed by those" "$(md5sum /etc/group)" "$before"
exit "$failed"
