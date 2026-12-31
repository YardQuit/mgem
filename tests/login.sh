#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks who gets in by SSH after libexec/mgem-service has said so, with a real sshd and real
# logins. It changes /etc/ssh and passwords, so it runs only as the root of a container that is
# thrown away.
set -uo pipefail
failed=0
. "$(dirname "${BASH_SOURCE[0]}")/container.sh" || exit 2
[ "$(id -u)" = 0 ] || { echo "This is for the root of a container." >&2; exit 2; }
service="$(dirname "$0")/../libexec/mgem-service"
file=/etc/ssh/sshd_config.d/01-mgem.conf

check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: $2, not $3"; failed=1; fi
}
# In the place of systemd, which a container has not: sshd takes its settings in anew.
systemctl() { echo "$*" >> /tmp/told; kill -HUP "$(cat /run/sshd.pid)"; sleep 0.5; }
export -f systemctl
rule() { bash "$service" "$@" 2> /tmp/said; }
into() { # how, as whom
    local way=(-o PasswordAuthentication=no -i /tmp/key) with=()
    [ "$1" = key ] || { way=(-o PubkeyAuthentication=no -o PreferredAuthentications=password,keyboard-interactive); with=(sshpass -p "open sesame"); }
    "${with[@]}" ssh -F none -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR -o ConnectTimeout=5 \
        "${way[@]}" -p 2222 "$2@127.0.0.1" id -un 2> /dev/null || echo refused
}
ways() { echo "$(into key root) $(into password root) $(into key dev) $(into password dev)"; }

ssh-keygen -q -A; ssh-keygen -q -t ed25519 -N "" -f /tmp/key
echo "root:open sesame" | chpasswd
install -d -m 700 /root/.ssh; install -m 600 /tmp/key.pub /root/.ssh/authorized_keys
install -d -m 700 -o dev -g dev /home/dev/.ssh; install -m 600 -o dev -g dev /tmp/key.pub /home/dev/.ssh/authorized_keys
# Many logins from one place are held off otherwise.
/usr/bin/sshd -p 2222 -o PerSourcePenalties=no; sleep 0.5

check "as Fedora has it" "$(ways)" "root refused dev dev"
rule ssh-root-off
check "root is refused, and others are not" "$(ways)" "refused refused dev dev"
rule ssh-passwords-off
check "keys only" "$(ways)" "refused refused dev refused"
rule ssh-root-on
check "root with a key only" "$(ways)" "root refused dev refused"
rule ssh-passwords-on
check "passwords too, but never for root" "$(ways)" "root refused dev dev"
check "sshd is told each time" "$(sort -u /tmp/told | paste -sd,) $(wc -l < /tmp/told)" "try-reload-or-restart sshd.service 4"
check "the file is root's alone, and what it says can be read" "$(stat -c %a:%U "$file" /etc/mgem/ssh | paste -sd,)" 600:root,644:root
check "both say the same" "$(diff <(sed '/^#/d; /^Match/,$d' "$file") /etc/mgem/ssh)" ""
check "nothing is left behind" "$(find /etc/ssh/sshd_config.d /etc/mgem -name '.*' | paste -sd,)" ""

usermod --lock dev
check "an account that is locked is let in with a key still, as Users says" "$(into key dev) $(into password dev)" "dev refused"
usermod --unlock dev

echo "PermitRootLogin yes" > /etc/ssh/sshd_config.d/00-other.conf
rule ssh-root-off
check "it holds against a file before it" "$? $(ways)" "0 refused refused dev dev"
rm /etc/ssh/sshd_config.d/00-other.conf
before="$(cat "$file" /etc/mgem/ssh)"
printf 'Match User root\n    PermitRootLogin yes\n' > /etc/ssh/sshd_config.d/00-match.conf
rule ssh-root-off
check "a part for root before it is told of" "$? $(cat /tmp/said)" \
    "2 /etc/ssh/sshd_config.d/00-match.conf decides this. Nothing was changed"
rm /etc/ssh/sshd_config.d/00-match.conf
echo "Nonsense yes" > /etc/ssh/sshd_config.d/99-broken.conf
rule ssh-passwords-off
check "with a broken file nothing is done" "$? $(cat /tmp/said)" "2 sshd does not accept its settings. Nothing was changed"
check "and all is as before" "$(cat "$file" /etc/mgem/ssh)" "$before"
rm /etc/ssh/sshd_config.d/99-broken.conf "$file"
printf 'Match User root\n    PermitRootLogin yes\n' > /etc/ssh/sshd_config.d/00-match.conf
rule ssh-root-off
check "a first file that is refused does not stay" "$([ -e "$file" ] && echo there)" ""
rm /etc/ssh/sshd_config.d/00-match.conf

# The files of others, for some people or places.
printf 'Match Group dev\n    PasswordAuthentication yes\nMatch Address 127.0.0.0/8\n    PermitRootLogin yes\n    PasswordAuthentication yes\n' \
    > /etc/ssh/sshd_config.d/99-match.conf
rule ssh-root-off; rule ssh-passwords-off
check "a later part for some changes nothing" "$(ways)" "refused refused dev refused"
rm /etc/ssh/sshd_config.d/99-match.conf "$file"
echo "PermitRootLogin yes" > /etc/ssh/sshd_config.d/02-installer.conf
rule ssh-passwords-on
check "root gets in with no password, also when only passwords were chosen" "$(ways)" "root refused dev dev"
rm /etc/ssh/sshd_config.d/02-installer.conf

echo 'OPTIONS="-o PasswordAuthentication=yes"' > /etc/sysconfig/sshd
kill "$(cat /run/sshd.pid)"; sleep 0.5; /usr/bin/sshd -p 2222 -o PerSourcePenalties=no -o PasswordAuthentication=yes; sleep 0.5
rule ssh-passwords-off
check "it holds against an option that sshd is started with" "$? $(into password dev) $(into key dev)" "0 refused dev"
rule ssh-passwords-on
echo 'OPTIONS="-o Nonsense=yes"' > /etc/sysconfig/sshd
rule ssh-passwords-off
check "with an option that sshd does not know nothing is done" "$? $(into password dev)" "2 dev"
rm /etc/sysconfig/sshd
mv /etc/mgem /etc/mgem.away; touch /etc/mgem
rule ssh-passwords-off
check "what cannot be shown holds all the same" "$? $(into password dev)" "2 refused"
rm /etc/mgem; mv /etc/mgem.away /etc/mgem
before="$(cat "$file")"
ssh-keygen() { kill -TERM $$; sleep 1; }; export -f ssh-keygen
rule ssh-root-off
check "stopped halfway, all is as before" "$(diff <(echo "$before") "$file") $(find /etc/ssh/sshd_config.d -name '.*')" " "
unset -f ssh-keygen
# What sshd takes for a part or for another file, however it is written.
while read -r line; do
    printf '%b\n' "$line" > /etc/ssh/sshd_config.d/00-odd.conf
    rule ssh-root-off
    check "seen before it: $line" "$?" 2
done <<'LINES'
=Match User dev
"" Match User dev
"Match" User dev
=Include /tmp/other
\tinclude /tmp/other
LINES
rm /etc/ssh/sshd_config.d/00-odd.conf
cp -p /etc/ssh/sshd_config /tmp/main
sed -i 's|^Include /etc|Include /tmp/other /etc|' /etc/ssh/sshd_config; rule ssh-root-off
check "a file read before the folder is seen" "$?" 2
cp -p /tmp/main /etc/ssh/sshd_config
rule ssh-root-off; sed -i 's/PasswordAuthentication no/PasswordAuthentication No/' "$file"; rule ssh-root-on
check "a word in other letters is kept" "$(grep -m 1 '^PasswordAuth' "$file")" "PasswordAuthentication no"
echo "PasswordAuthentication maybe" > "$file"; rule ssh-root-off
check "one that means nothing is not guessed at" "$? $(cat "$file")" "2 PasswordAuthentication maybe"
rm "$file"; rule ssh-root-on
check "no ticket lets root in" "$(sshd -T -C user=root,host=a,addr=1.2.3.4 | grep -ciE '^(gssapi|hostbased)authentication no')" 2
before="$(cat "$file")"
echo "Nonsense yes" > /etc/ssh/sshd_config.d/99-broken.conf
stayed=""
for pause in 0 0.01 0.02 0.03 0.05 0.08 0.12; do
    bash "$service" ssh-root-off 2> /dev/null & sleep "$pause"; kill -TERM $! 2> /dev/null; kill -INT $! 2> /dev/null; wait $!
    [ "$(cat "$file")" = "$before" ] || stayed+="$pause "
done
check "stopped at any time, a refused one does not stay" "$stayed" ""
rm /etc/ssh/sshd_config.d/99-broken.conf
for wrong in ssh-root "ssh-root-off now" ssh-passwords-no; do
    # The words are apart.
    rule $wrong
    check "refused: $wrong" "$?" 2
done
exit "$failed"
