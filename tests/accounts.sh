#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks how libexec/mgem-service changes an account, with the real accountsservice. It makes and removes
# accounts, so it runs only as the root of a container that is thrown away.
set -uo pipefail
failed=0
. "$(dirname "${BASH_SOURCE[0]}")/container.sh" || exit 2
[ "$(id -u)" = 0 ] || { echo "This is for the root of a container." >&2; exit 2; }
service="$(dirname "$0")/../libexec/mgem-service"

check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: $2, not $3"; failed=1; fi
}
# Runs it for who is logged in with this number, as pkexec does, and says how it ended and why.
by() {
    local said code
    said="$(PKEXEC_UID="$1" bash "$service" "${@:2}" 2>&1)"; code=$?
    [ "$code" = 0 ] && echo done || echo "$code ${said##*$'\n'}"
}
person() { # a name, with "admin" for an administrator and "none" for one without a password
    useradd "$1"
    [[ " $* " != *" admin "* ]] || usermod -aG wheel "$1"
    [[ " $* " == *" none "* ]] || usermod -p '$y$made$up' "$1"
}
is_admin() { id -nG "$1" | grep -qw wheel && echo yes || echo no; }

mkdir -p /run/dbus && dbus-daemon --system --fork
on_bus() { for _ in $(seq 100); do busctl --list 2> /dev/null | grep -q "^$1 .* [0-9]" && return; sleep 0.1; done; echo "FAIL no $1"; exit 1; }
/usr/lib/polkit-1/polkitd --no-debug > /dev/null 2>&1 &
on_bus org.freedesktop.PolicyKit1
/usr/libexec/accounts-daemon > /dev/null 2>&1 &
on_bus org.freedesktop.Accounts
# An account that the image has.
usermod -G "" dev
person anna admin; person bo admin; person cy; person di admin none
anna="$(id -u anna)" bo="$(id -u bo)" cy="$(id -u cy)" di="$(id -u di)"
usermod -aG audio,video bo
last="2 No other administrator can log in"
own="2 This is your own account"

check "one's own account stays an administrator" "$(by "$anna" user-standard anna "$anna") $(is_admin anna)" "$own yes"
check "one's own account is not removed" "$(by "$anna" user-remove anna "$anna")" "$own"
check "one of two is no administrator any more" "$(by "$anna" user-standard bo "$bo") $(is_admin bo)" "done no"
check "and is in the other groups still" "$(id -nG bo | tr ' ' '\n' | sort | paste -sd,)" audio,bo,video
check "one without a password does not count as another" "$(by "$cy" user-standard anna "$anna") $(is_admin anna)" "$last yes"
check "nor is the last one removed" "$(by "$cy" user-remove anna "$anna") $(id -un anna)" "$last anna"

usermod -aG wheel bo
for state in "usermod -L bo" "usermod -e 2020-01-01 bo" "usermod -s /usr/sbin/nologin bo" "usermod -s /opt/gone bo" \
        "chage -d 2020-01-01 -M 30 -I 5 bo" "passwd -d bo"; do
    kept="$(getent shadow bo)" shell="$(getent passwd bo | cut -d: -f7)"
    $state > /dev/null 2>&1
    check "nor does another one after: $state" "$(by "$cy" user-standard anna "$anna")" "$last"
    sed -i "s|^bo:.*|$kept|" /etc/shadow; usermod -s "$shell" bo
done
# Two at the same moment, each for the other one.
by "$cy" user-standard anna "$anna" > /tmp/one & by "$cy" user-standard bo "$bo" > /tmp/two & wait %3 %4
check "of two at once one is left" "$(cat /tmp/one /tmp/two | sort | paste -sd,) $(is_admin anna)$(is_admin bo | tr -d '\n')" \
    "$last,done $(is_admin anna)$([ "$(is_admin anna)" = yes ] && echo no || echo yes)"
usermod -aG wheel anna; usermod -aG wheel bo

password_of() { getent shadow "$1" | cut -d: -f2; }
check "one's own account is not locked" "$(by "$anna" user-lock anna "$anna") $(password_of anna)" "$own \$y\$made\$up"
check "another one is" "$(by "$anna" user-lock bo "$bo") $(password_of bo)" "done !\$y\$made\$up"
check "the last administrator is not" "$(by "$cy" user-lock anna "$anna") $(password_of anna)" "$last \$y\$made\$up"
check "a password works again" "$(by "$cy" user-unlock bo "$bo") $(password_of bo)" "done \$y\$made\$up"
check "without a password there is nothing to unlock" "$(by "$anna" user-unlock di "$di") $(password_of di)" \
    "2 This account has no password yet. Give it one first !"
usermod -p '!!' di
check "also with two signs for it" "$(by "$anna" user-unlock di "$di" | cut -c1) $(password_of di)" "2 !!"

shell_of() { getent passwd "$1" | cut -d: -f7; }
check "a shell is changed, also one's own" "$(by "$anna" user-shell anna "$anna" /usr/bin/sh) $(shell_of anna)" "done /usr/bin/sh"
install -m 755 /usr/bin/true /opt/unlisted
install -m 644 /usr/bin/true /opt/unable
printf '%s\n' /opt/gone /opt/unable /opt /usr/sbin/nologin "# /opt/unlisted" "/opt/unlisted here" >> /etc/shells
for wrong in /opt/unlisted /opt/gone /opt/unable /opt /usr/sbin/nologin /usr/bin/bas '/usr/bin/.*' bash "" $'/usr/bin/bash\n/opt/unlisted'; do
    check "refused as a shell: ${wrong@Q}" "$(by "$anna" user-shell cy "$cy" "$wrong") $(shell_of cy)" \
        "2 This shell is not in /etc/shells, or is gone /bin/bash"
done

for wrong in "root 0" "nobody 65534" "none 1001" "cy $anna" "cy 0$cy" "cy" "cy $cy more" "--root $cy" "cy $cy;id" ; do
    # The words are apart.
    check "refused: $wrong" "$(by "$anna" user-remove $wrong | cut -c1)$(by "$anna" user-lock $wrong | cut -c1)" 22
done
check "and nobody is gone" "$(id -un root nobody cy 2>&1 | paste -sd,)" root,nobody,cy

# The picture that somebody gives AccountsService, as the login screen has it.
faces() { /mgem/dist/helpers/mgem-faces "$@" 2> /dev/null | jq -c 'map_values([.drawing, (.picture | startswith("data:image/png;base64,"))])'; }
icon() { setpriv --reuid "$cy" --regid "$cy" --clear-groups busctl call org.freedesktop.Accounts "/org/freedesktop/Accounts/User$cy" \
    org.freedesktop.Accounts.User SetIconFile s "$1" > /dev/null 2>&1 || echo refused; }
echo '<svg xmlns="http://www.w3.org/2000/svg" width="9" height="9"><circle cx="5" cy="5" r="4"/></svg>' > /home/cy/owl.svg
python3 -I "$(dirname "$0")/../qml/Mgem/Pictures/read.py" --face - /tmp/owl.png owl < /home/cy/owl.svg
check "a picture is made" "$? $(file -b /tmp/owl.png | grep -o '192 x 192')" "0 192 x 192"
chmod 644 /tmp/owl.png /home/cy/owl.svg
check "without one nothing is told" "$(faces cy anna none)" "{}"
check "a picture is there for everybody" "$(icon /tmp/owl.png)$(setpriv --reuid 65534 --clear-groups bash -c "$(declare -f faces); faces cy anna")" \
    '{"cy":["owl",true]}'
check "AccountsService takes any file, and it is left out" "$(icon /home/cy/owl.svg)$(faces cy)" "{}"
icon /tmp/owl.png
check "one is taken away" "$(icon "")$(faces cy)" "{}"

rm /home/cy/owl.svg; touch /home/cy/kept
install -m 644 "$0" /var/lib/AccountsService/icons/cy
check "an account is removed" "$(by "$anna" user-remove cy "$cy") $(id cy 2>&1)" "done id: 'cy': no such user"
check "with its picture, and without its files" "$(ls /var/lib/AccountsService/icons) $(ls /home/cy)" " kept"
check "an administrator is, while there is another" "$(by "$anna" user-remove bo "$bo")" "done"
exit "$failed"
