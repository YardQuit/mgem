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

# Nothing of this is remembered by polkit, for which "keep" would stand in the policy.
check "every command that changes something asks for the password each time" "$(python3 -I - "$service" <<'PY'
import re, sys, xml.etree.ElementTree as tree
from pathlib import Path
root = Path(sys.argv[1]).parent.parent
program = Path(sys.argv[1]).read_text().split('\nwork=""\n')[1]
wanted = set(re.findall(r"^\d:([a-z-]+)\)", program, re.M)) | set(re.findall(r"= (user-[a-z]+) \]", program))
known = {}
for action in tree.parse(root / "packaging/polkit/org.mgem.service.policy").iter("action"):
    marks = {one.get("key").rpartition(".")[2]: one.text for one in action.iter("annotate")}
    known[marks["argv1"]] = [one.text for one in action.find("defaults")]
    # Nothing of ours comes after what whoever asks can make long.
    words = action.find("message").text
    assert "$" not in words or words.endswith(": $(command_line)") and words.count("$") == 1, words
    assert marks["argv1"] not in ("user-add", "user-groups") or "Some groups let it do as much as an administrator." in words
    assert marks["argv1"] != "user-password" or "unlocks" in words
    assert marks["path"] == "/usr/libexec/mgem-service" and action.get("id") == "org.mgem.service." + marks["argv1"]
print(sorted(wanted ^ set(known)), {tuple(one) for one in known.values()}, len(known) > 15)
PY
)" "['groups', 'shells'] {('auth_admin', 'auth_admin', 'auth_admin')} True"
check "programs that hear a password cannot be read, and so neither what they know" \
    "$(grep -cE '^%attr\(0711, root, root\) .*/mgem-(password|polkit-agent|greeter-login)$' "$(dirname "$0")/../packaging/mgem-helpers.spec")" 3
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
# A shell that only root can run.
install -m 700 /usr/bin/true /opt/closed; echo /opt/closed >> /etc/shells
for state in "usermod -L bo" "usermod -e 2020-01-01 bo" "usermod -s /usr/sbin/nologin bo" "usermod -s /opt/gone bo" "usermod -s /opt/closed bo" \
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
for wrong in /opt/unlisted /opt/closed /opt/gone /opt/unable /opt /usr/sbin/nologin /usr/bin/bas '/usr/bin/.*' bash "" $'/usr/bin/bash\n/opt/unlisted'; do
    check "refused as a shell: ${wrong@Q}" "$(by "$anna" user-shell cy "$cy" "$wrong") $(shell_of cy)" \
        "2 This shell is not in /etc/shells, or the account cannot run it /bin/bash"
done

can_choose="$(setpriv --reuid "$cy" --regid "$cy" --clear-groups bash "$service" shells)"
check "those that can be chosen are told to anybody" "$(grep -cx /usr/bin/bash <<< "$can_choose") $(grep -cE '^/opt|nologin' <<< "$can_choose")" "1 0"

# What runs as the account gets no hold of the lock, and is in the account's other groups.
groupadd allowed; usermod -aG allowed cy
install -m 750 -g allowed /usr/bin/true /opt/allowed; echo /opt/allowed >> /etc/shells
mv /usr/bin/test /usr/bin/real-test
cat > /usr/bin/test <<'SH'
#!/usr/bin/bash
[ "$(id -u)" = 0 ] || ls -l /proc/self/fd | grep mgem-accounts.lock >> /tmp/held
exec /usr/bin/real-test "$@"
SH
chmod 755 /usr/bin/test; install -m 666 /dev/null /tmp/held
check "a shell that only a group may run is one for who is in it" "$(by "$anna" user-shell cy "$cy" /opt/allowed) $(shell_of cy)" "done /opt/allowed"
check "and for nobody else" "$(by "$anna" user-shell di "$di" /opt/allowed | cut -c1)" 2
check "a program of the account does not get the lock" "$(cat /tmp/held)" ""
mv /usr/bin/real-test /usr/bin/test; usermod -s /bin/bash cy

for wrong in "root 0" "nobody 65534" "none 1001" "cy $anna" "cy 0$cy" "cy" "cy $cy more" "--root $cy" "cy $cy;id" ; do
    # The words are apart.
    check "refused: $wrong" "$(for what in remove lock admin password picture; do by "$anna" user-$what $wrong <<< "long enough" | cut -c1; done | tr -d '\n')" 22222
    check "nor a name for: $wrong" "$(by "$anna" user-name $wrong "A Name" | cut -c1)" 2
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
check "AccountsService takes any file, and it is told but not shown" "$(icon /home/cy/owl.svg)$(faces cy)" '{"cy":["",false]}'
icon /tmp/owl.png
check "one is taken away" "$(icon "")$(faces cy)" "{}"

# The same by an administrator, from the input.
check "another one's picture is changed" "$(by "$anna" user-picture cy "$cy" < /tmp/owl.png) $(faces cy)" 'done {"cy":["owl",true]}'
cat /tmp/owl.png <(head -c 300000 /dev/zero) > /tmp/large
for wrong in /home/cy/owl.svg /tmp/large /etc/shadow; do
    check "refused as a picture: $wrong" "$(by "$anna" user-picture cy "$cy" < "$wrong") $(faces cy)" '2 This cannot be the picture of an account {"cy":["owl",true]}'
done
# One that is far too long. How much of it was read is where the file stands afterwards.
truncate -s 50M /tmp/endless; exec 7< /tmp/endless
by "$anna" user-picture cy "$cy" <&7 > /dev/null
check "no more is read of a picture than one can have" "$(($(sed -n 's/^pos:\t//p' /proc/$$/fdinfo/7) < 1000000))" 1
exec 7<&-
stat() { command stat -c "%a %U" "${!#%/*}" > /tmp/mode; command stat "$@"; }; export -f stat
by "$anna" user-picture cy "$cy" < /tmp/owl.png > /dev/null
check "it lies where nobody else gets" "$(cat /tmp/mode)" "700 root"
unset -f stat
check "and taken away" "$(by "$anna" user-picture cy "$cy" < /dev/null) $(faces cy) $(ls /var/lib/AccountsService/icons)" "done {} "
check "nothing is left of them" "$(ls -d /tmp/tmp.* 2> /dev/null)" ""

real_of() { getent passwd "$1" | cut -d: -f5; }
for real in "Cy Ek" "-Ünal <b>" ""; do
    check "a full name is changed: ${real@Q}" "$(by "$anna" user-name cy "$cy" "$real") $(real_of cy)" "done $real"
done
for wrong in "a:b" "a,b" $'a\nb' $'a\tb' "$(printf 'a%.0s' {1..401})"; do
    check "refused as a full name: ${wrong:0:9}" "$(by "$anna" user-name cy "$cy" "$wrong") $(real_of cy)" "2 This cannot be a full name "
done

opens() { python3 -I -c 'import ctypes, sys
library = ctypes.CDLL("libcrypt.so.2"); library.crypt.restype = ctypes.c_char_p
print("opens" if library.crypt(sys.argv[2].encode(), sys.argv[1].encode()).decode() == sys.argv[1] else "stays shut")' "$(password_of "$1")" "$2"; }
check "a password is given" "$(by "$anna" user-password di "$di" <<< 'a: "good" one å') $(opens di 'a: "good" one å')" "done opens"
root="$(password_of root)"
check "only one line of it counts" "$(by "$anna" user-password di "$di" <<< $'other words\nroot:taken over') $(opens di "other words")" "done opens"
check "and nobody else gets one" "$(password_of root)" "$root"
for wrong in "" $'a\tb' "$(printf 'a%.0s' {1..501})"; do
    check "refused as a password: ${wrong:0:9}" "$(by "$anna" user-password di "$di" <<< "$wrong") $(opens di "other words")" "2 This cannot be a password opens"
done
check "also one that never ends" "$(printf 'half a line' | by "$anna" user-password di "$di") $(opens di "other words")" "2 This cannot be a password opens"

mkfifo /tmp/silent; exec 6<> /tmp/silent
timeout 25 bash "$service" user-password di "$di" <&6 > /dev/null 2>&1
check "one that does not come is not waited for, as all others wait meanwhile" "$?" 2
exec 6>&-

# Whoever looks at the processes sees no password.
mv /usr/bin/chpasswd /usr/bin/real-chpasswd
cat > /usr/bin/chpasswd <<'SH'
#!/usr/bin/bash
cat /proc/[0-9]*/cmdline /proc/[0-9]*/environ 2> /dev/null | tr '\0' '\n' | grep -c "[u]nseen by all" > /tmp/seen
exec /usr/bin/real-chpasswd
SH
chmod 755 /usr/bin/chpasswd
# From a file, as the test is a process too.
echo "unseen by all" > /tmp/word
check "a password is in no argument and no environment" "$(by "$anna" user-password di "$di" < /tmp/word) $(opens di "unseen by all") $(cat /tmp/seen)" \
    "done opens 0"
mv /usr/bin/real-chpasswd /usr/bin/chpasswd
usermod -L di
check "a new one unlocks the account, as the question says" "$(by "$anna" user-password di "$di" < /tmp/word) $(opens di "unseen by all")" "done opens"

usermod -G audio di
usermod() { :; }; export -f usermod
check "nobody is called an administrator who is none" "$(by "$anna" user-admin di "$di") $(is_admin di)" "2 The account could not be changed no"
unset -f usermod
check "an administrator is made" "$(by "$anna" user-admin di "$di") $(is_admin di) $(id -nG di)" "done yes di wheel audio"

groupadd shared
check "an account is made, with all that belongs to it" "$(by "$anna" user-add eva standard audio shared -- "Eva Ek" <<< "long enough") \
$(id -nG eva | tr ' ' '\n' | sort | paste -sd,) $(real_of eva) $(opens eva "long enough")" "done audio,eva,shared Eva Ek opens"
check "also an administrator without a full name" "$(by "$anna" user-add finn admin -- "" <<< "long enough") $(is_admin finn) $(real_of finn)" "done yes "
check "one that is there is left alone" "$(by "$anna" user-add eva admin -- "Other" <<< "not this") $(is_admin eva) $(opens eva "long enough")" \
    "2 There is an account with that name no opens"
while IFS='|' read -r name kind groups real; do
    # The groups are apart.
    check "refused: $name $kind $groups -- $real" "$(by "$anna" user-add "$name" "$kind" $groups -- "$real" <<< "long enough" | cut -c1) $(getent passwd gun)" "2 "
done <<'LIST'
gun|other||
gun|standard||a:b
gun|standard|wheel|
gun|standard|none|
gun|standard|audio audio|
gun|standard|-audio|
gun|standard|-- audio|
Gun|standard||
--gun|standard||
gun:x|standard||
LIST
check "nor without the sign where the groups end" "$(by "$anna" user-add gun standard audio Gun <<< "long enough") $(getent passwd gun)" \
    "2 The full name is missing "
# Those of the first line exist here or not; a package that comes later takes a group with such a name for its own.
powerful="$(bash "$service" groups)"
check "the groups that give power are told" "$(head -n 1 <<< "$powerful"), $(tail -n +2 <<< "$powerful" | grep -ow "docker\|input\|mock" | paste -sd ' ')" \
    "root wheel sudo empower, docker input mock"
before="$(getent passwd)"
check "and are no usernames" "$(for name in $powerful docker sudo mock; do by "$anna" user-add "$name" standard -- "" <<< "long enough"; done | sort -u)" \
    "2 This name is kept for a group of the system"
check "so there are no such accounts" "$(getent passwd)" "$before"
flock /run/mgem-accounts.lock sleep 2 & sleep 0.3; start=${EPOCHREALTIME/./}
check "an account waits until another change is done" "$(by "$anna" user-add ida standard -- "" <<< "long enough") $((${EPOCHREALTIME/./} - start > 1500000))" "done 1"
wait $!
check "nor without a password" "$(by "$anna" user-add gun standard -- "" < /dev/null) $(getent passwd gun)" "2 This cannot be a password "
# When something fails on the way, it is told how far it came.
chpasswd() { return 1; }; export -f chpasswd
check "one without its password is told" "$(by "$anna" user-add gun standard audio -- "" <<< "long enough") $(id -un gun)" \
    "2 The account is made, but has no password yet and is not in the groups gun"
unset -f chpasswd
usermod() { [ "$1" != --append ] && command usermod "$@"; }; export -f usermod
check "and one without its groups" "$(by "$anna" user-add hans standard audio -- "" <<< "long enough") $(opens hans "long enough")" \
    "2 The account is made, but was not put in the groups opens"
check "so are groups of which some were left" "$(by "$anna" user-groups eva "$(id -u eva)" -shared tape) $(id -nG eva)" \
    "2 The account was taken out of shared, but could not be put in tape eva audio"
unset -f usermod

rm /home/cy/owl.svg; touch /home/cy/kept
install -m 644 "$0" /var/lib/AccountsService/icons/cy
check "an account is removed" "$(by "$anna" user-remove cy "$cy") $(id cy 2>&1)" "done id: 'cy': no such user"
check "with its picture, and without its files" "$(ls /var/lib/AccountsService/icons) $(ls /home/cy)" " kept"
check "an administrator is, while there is another" "$(by "$anna" user-remove bo "$bo")" "done"
exit "$failed"
