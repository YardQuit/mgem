# SPDX-License-Identifier: GPL-3.0-or-later
# Read by the tests of the keys. Gives them a home folder and a folder for gpg of their own, with a made-up pinentry and
# a made-up key server, and ends the test anywhere else than in the container.
[ -e /run/.containerenv ] || { echo "This changes keys, so it runs only in the container." >&2; exit 2; }
HOME="$(mktemp -d /tmp/own.XXXX)" && GNUPGHOME="$HOME/g" && export HOME GNUPGHOME && mkdir -m 700 "$GNUPGHOME" || exit 2
export LC_ALL=C.UTF-8
unset SSH_AUTH_SOCK XDG_CONFIG_HOME XDG_STATE_HOME XDG_CACHE_HOME XDG_DATA_HOME
case "$(gpgconf --list-dirs homedir) $(gpgconf --list-dirs agent-socket)" in
"$GNUPGHOME $GNUPGHOME"/* | "$GNUPGHOME $XDG_RUNTIME_DIR/gnupg/d."*) ;;
*) echo "gpg has another folder than the one of the test." >&2; exit 2 ;;
esac
server="$HOME/server"; mkdir "$server" "$HOME/out"
address=hkp://127.0.0.1:11371
trap 'gpgconf --kill all; [ -z "${SSH_AGENT_PID:-}" ] || kill "$SSH_AGENT_PID"; [ -z "${serving:-}" ] || kill "$serving"; rm -rf "$HOME"' EXIT
cp "$(dirname "${BASH_SOURCE[0]}")/made_up_pinentry.py" "$HOME/pinentry" && chmod +x "$HOME/pinentry"
echo "pinentry-program $HOME/pinentry" > "$GNUPGHOME/gpg-agent.conf"
# The container has no servers for names.
echo standard-resolver > "$GNUPGHOME/dirmngr.conf"

# The next answers of the person at pinentry, who knows nothing from before.
words() { printf '%s\n' "$@" > "$HOME/words"; : > "$HOME/asked"; gpgconf --kill gpg-agent; }
asked() { grep -c GETPIN "$HOME/asked"; }
quietly() { gpg --batch --quiet --no-tty "$@" 2> /dev/null; }
# Makes an SSH key without the scripts, with its public part and the password of the tests, unless another is given.
new_ssh_key() { # file, comment, password, more for ssh-keygen
    mkdir -p -m 700 "$HOME/.ssh"
    ssh-keygen -q -t ed25519 -N "${3-one word}" -C "$2" -f "$HOME/.ssh/$1" "${@:4}"
}
# Makes a key without the scripts, on a day in the past where that is given.
new_key() { # address, term, days ago
    quietly --faked-system-time "$(date -d "${3:-0} days ago" +%s)" --yes --quick-generate-key -- "$1" default \
        default "$2"
}
print_of() { quietly --with-colons --list-keys -- "$1" | awk -F: '/^fpr/ { print $10; exit }'; }
subkey_of() { quietly --with-colons --with-subkey-fingerprint --list-keys -- "$1" | awk -F: \
    '/^fpr/ { last = $10 } END { print last }'; }
serve() {
    "$(dirname "${BASH_SOURCE[0]}")/made_up_keyserver.py" 11371 "$server" &
    serving=$!
    for _ in $(seq 50); do (: < /dev/tcp/127.0.0.1/11371) 2> /dev/null && break; sleep 0.1; done
}
told() { paste -sd, "$server/log" 2> /dev/null; }
