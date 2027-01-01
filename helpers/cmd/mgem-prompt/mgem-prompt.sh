# SPDX-License-Identifier: GPL-3.0-or-later
# MGEM's prompt, which mgem-prompt draws. The package installs this as /etc/profile.d/zz-mgem-prompt.sh, after what
# else is there, and "mgem-prompt install" as ~/.local/share/mgem/mgem-prompt.sh, for one account.
# It takes only the place of a prompt that the system sets: one of the person's own is left alone.

# sh reads this folder too.
[ -n "${BASH_VERSION-}" ] || return 0
case $- in *i*) ;; *) return 0 ;; esac

# Whether PS1 is one that a system sets.
_mgem_prompt_is_system() {
    case $1 in
        # Fedora and Arch, Bash itself, Debian, Alpine.
        '[\u@\h \W]\$ ' | '\s-\v\$ ' | '${debian_chroot:+($debian_chroot)}\u@\h:\w\$ ' | '\h:\w\$ ') ;;
        # Fedora's bash-color-prompt, Toolbox and Distrobox.
        '${PROMPT_START@P}'*'\$${PROMPT_END:+\[\e[0m\]} ' | *'⬢ '*'[\u@\h \W]\$ ' | '📦[\u@'*' \W]\$ ') ;;
        # The coloured ones that Debian and Ubuntu, and Raspberry Pi OS, put into each new ~/.bashrc.
        '${debian_chroot:+($debian_chroot)}\[\033[01;32m\]\u@\h\[\033[00m\]:\[\033[01;34m\]\w\[\033[00m\]\$ ') ;;
        '${debian_chroot:+($debian_chroot)}\[\033[01;32m\]\u@\h\[\033[00m\]:\[\033[01;34m\]\w \$\[\033[00m\] ') ;;
        *) return 1 ;;
    esac
}

# Sets _mgem_prompt to what the program draws now, or to nothing when it is switched off or cannot run.
_mgem_prompt_draw() {
    local status=$1 took= out= sure= number='\!'
    # The number that the next command gets in the history. It grows when a line was saved there. When it has not, the
    # last line there can be the same command as this one, or an older one: then it comes with a "?" before it.
    number=${number@P}
    if [[ ${_mgem_prompt_start-} ]]; then
        took=$(((${EPOCHREALTIME//[!0-9]/} - _mgem_prompt_start) / 1000))
        ((number > _mgem_prompt_number)) || sure='? '
    fi
    _mgem_prompt_number=$number
    if [[ ${_mgem_prompt_start-} ]]; then
        out=$({ printf %s "$sure"; HISTTIMEFORMAT= history 1 2> /dev/null || :; } |
            "$_mgem_prompt_program" prompt "$status" "$took" "$_mgem_prompt_state" 2> /dev/null) || out=
    else
        out=$("$_mgem_prompt_program" prompt "$status" "$took" "$_mgem_prompt_state" 2> /dev/null < /dev/null) || out=
    fi
    _mgem_prompt_start=
    _mgem_prompt=
    [[ $out != *$'\n'* ]] || _mgem_prompt=${out#*$'\n'}
    [[ -z $out ]] || _mgem_prompt_state=${out%%$'\n'*}
}

# Run before each prompt: draws it, after deciding whether PS1 is for it to have.
_mgem_prompt_command() {
    local status=$? mark='${_mgem_prompt-}' head= tail= inner fixed
    # Whatever the shell says of unset names holds again after this.
    local -
    set +u
    # A PS1 or PS0 that cannot be changed is the person's own, or would give an error at every prompt.
    fixed=${PS1@a}${PS0@a}
    if [[ $fixed != *r* && ${PS1-} == *"$mark"* ]]; then
        _mgem_prompt_draw "$status"
        [[ $_mgem_prompt ]] && shopt -q promptvars || PS1=${PS1/"$mark"/"$_mgem_prompt_system"}
    else
        inner=${PS1-}
        # VTE and systemd put something before and after the system's prompt, and Debian's ~/.bashrc the title of the
        # window before it, which stays there.
        local before='\[\e]133;D;$?\e\\\e]133;A\e\\\]' after='\[\e]133;B\e\\\]' title='\[\e]0;\u@\h: \w\a\]'
        [[ $inner != "$before"* ]] || head+=$before inner=${inner#"$before"}
        [[ $inner != *"$after" ]] || tail=$after inner=${inner%"$after"}
        [[ -z ${SHELL_PROMPT_PREFIX-} || $inner != "$SHELL_PROMPT_PREFIX"* ]] ||
            head+=$SHELL_PROMPT_PREFIX inner=${inner#"$SHELL_PROMPT_PREFIX"}
        [[ -z ${SHELL_PROMPT_SUFFIX-} || $inner != *"$SHELL_PROMPT_SUFFIX" ]] ||
            tail=$SHELL_PROMPT_SUFFIX$tail inner=${inner%"$SHELL_PROMPT_SUFFIX"}
        [[ $inner != "$title"* ]] || head+=$title inner=${inner#"$title"}
        # Debian's shows the name of a chroot, which ours does not, so there it stays.
        if [[ $fixed != *r* && ! (${debian_chroot-} && $inner == *debian_chroot*) ]] &&
            _mgem_prompt_is_system "$inner" && shopt -q promptvars; then
            _mgem_prompt_draw "$status"
            if [[ $_mgem_prompt ]]; then
                _mgem_prompt_system=$inner
                PS1=$head$mark$tail
                # A shell below has no _mgem_prompt to show.
                export -n PS1
            fi
        elif [[ -z ${_mgem_prompt_seen-} || $fixed == *r* ]]; then
            # At the first prompt it is the person's own, so this has no more to do here.
            local i
            if [[ ${PROMPT_COMMAND@a} != *r* ]]; then
                for i in "${!PROMPT_COMMAND[@]}"; do
                    [[ ${PROMPT_COMMAND[i]} != _mgem_prompt_command ]] || unset 'PROMPT_COMMAND[i]'
                done
            fi
            [[ ${PS0@a} == *r* ]] || PS0=${PS0/"$_mgem_prompt_timer"/}
            return 0
        fi
    fi
    _mgem_prompt_seen=1
    # PS0 is shown as a command starts, which notes the time. A DEBUG trap is left to whoever wants one.
    [[ ${PS0-} == *"$_mgem_prompt_timer"* ]] || PS0=$_mgem_prompt_timer${PS0-}
}

# Bash 5.1 has PROMPT_COMMAND as a list. Root's shell, a terminal that knows no colours and a shell in the manner of
# sh keep the system's prompt.
if ((BASH_VERSINFO[0] * 100 + BASH_VERSINFO[1] >= 501 && EUID != 0)) && [[ ${TERM:-dumb} != dumb ]] &&
    ! shopt -qo posix && [[ ${PROMPT_COMMAND[*]-} != *_mgem_prompt_command* ]] &&
    # What cannot be changed is left alone.
    ! [[ $(declare -p PROMPT_COMMAND PS0 2> /dev/null) =~ (^|$'\n')"declare -"[a-zA-Z]*r ]]; then
    # It is found from where this file is, so that a container finds both below /run/host.
    case ${BASH_SOURCE[0]} in
        */.local/share/mgem/*) _mgem_prompt_program=${BASH_SOURCE[0]%/.local/share/mgem/*}/.local/bin/mgem-prompt ;;
        *) _mgem_prompt_program=${BASH_SOURCE[0]%/etc/profile.d/*}/usr/libexec/mgem-prompt ;;
    esac
    if [[ -x $_mgem_prompt_program ]]; then
        _mgem_prompt= _mgem_prompt_state=0 _mgem_prompt_number= _mgem_prompt_start= _mgem_prompt_seen= _mgem_prompt_none=-
        _mgem_prompt_system='[\u@\h \W]\$ '
        _mgem_prompt_timer='${_mgem_prompt_none:$((_mgem_prompt_start=${EPOCHREALTIME//[!0-9]/},0)):0}'
        # /etc/bashrc, read after this at login, sets the title of the window only when there is no command yet.
        declare -p PROMPT_COMMAND &> /dev/null || PROMPT_COMMAND=('')
        PROMPT_COMMAND+=(_mgem_prompt_command)
    fi
fi
