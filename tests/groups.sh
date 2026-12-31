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
groups_for_anna() { bash "$service" user-groups anna 1234 "$@"; }
groups_of() { id -nG "$1" | tr ' ' '\n' | sort | paste -sd,; }

useradd -u 1234 anna; useradd -r helper
groups_for_anna dialout
check "one is added" "$(groups_of anna)" anna,dialout
groups_for_anna audio video
check "the others stay" "$(groups_of anna)" anna,audio,dialout,video

# A group that only the image has, in /usr/lib/group, and a last line without an end.
sed -i 's/^group:.*/group: files altfiles/' /etc/nsswitch.conf
getent() { case "$2" in far) echo "far:x:777:" ;; empower) echo "empower:x:958:" ;; *) command getent "$@" ;; esac; }
export -f getent
printf 'boss:x:10:\nnear:x:776:' >> /etc/group
groups_for_anna far near
check "one that only the image has is copied" "$(grep -E '^(near|far):' /etc/group | paste -sd,)" near:x:776:anna,far:x:777:anna

python3 - <<'PY' &
import fcntl, time
with open("/etc/.pwd.lock", "a") as lock:
    fcntl.lockf(lock, fcntl.LOCK_EX)
    time.sleep(2)
PY
sleep 0.5; start=$SECONDS
groups_for_anna audio
check "it waits for others that change accounts" "$((SECONDS - start >= 1)) $?" "1 0"

# Somebody else is in them too, and the account is in one that nobody has shown.
usermod -aG audio,video helper
usermod -aG wheel anna
groups_for_anna -audio lp -near
check "it leaves the groups with a sign and no other" "$? $(groups_of anna)" "0 anna,dialout,far,lp,video,wheel"
check "others stay in them" "$(id -nG helper | tr ' ' '\n' | sort | paste -sd,)" audio,helper,video
groups_for_anna -audio -tape
check "one that it was not in is no fault" "$? $(groups_of anna)" "0 anna,dialout,far,lp,video,wheel"
# Its members are in the image's own file.
getent() { case "$2" in kept) echo "kept:x:779:anna" ;; *) command getent "$@" ;; esac; }
id() { [ "$1" = -nG ] && echo "$(command id "$@") kept" || command id "$@"; }
export -f getent id
echo 'kept:x:779:' >> /etc/group
said="$(groups_for_anna -kept 2>&1)"
check "one that it cannot be taken out of is told" "$? $said" "2 The account could not be taken out of kept"
unset -f id; unset -f getent
getent() { case "$2" in empower) echo "empower:x:958:" ;; *) command getent "$@" ;; esac; }; export -f getent
groupadd sudo; groupadd -g 1300 shared; useradd -u 1235 -g shared bo

before="$(md5sum /etc/group)"
for wrong in "root 0 audio" "helper $(id -u helper) audio" "nobody 65534 audio" "none 1234 audio" "--root 1234 audio" "anna 1234 wheel" "anna 1234 root" \
        "anna 1234 empower" "anna 1234 sudo" "anna 1234 boss" "anna 1234 none" "anna 1234 audio,wheel" "anna 1234 0" "anna 1234 audio wheel" "anna 1234" "anna" \
        "anna 1234 audio audio" "anna 1234 audio -audio" "anna 1235 audio" "anna audio" "anna 1234 -wheel" "anna 1234 -boss" "anna 1234 --audio" \
        "anna 1234 -" "anna 1234 -G" "anna 1234 lp -wheel" "anna 1234 -anna" "bo 1235 -shared" "anna 1234 anna" "bo 1235 shared" \
        "anna 1234 adm audio cdrom dialout disk floppy games input kvm lock tape users video"; do
    # The words are apart.
    bash "$service" user-groups $wrong > /dev/null 2>&1
    check "refused: $wrong" "$?" 2
done
groups_for_anna $'audio\nwheel' > /dev/null 2>&1
check "refused: a name of two lines" "$?" 2
check "and nothing is changed by those" "$(md5sum /etc/group)" "$before"
exit "$failed"
