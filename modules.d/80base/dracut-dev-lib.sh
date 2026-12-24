#!/bin/sh

# replaces all occurrences of 'search' in 'str' with 'replacement'
#
# str_replace str search replacement
#
# example:
# str_replace '  one two  three  ' ' ' '_'
str_replace() {
    local in="$1"
    local s="$2"
    local r="$3"
    local out=''

    while [ "${in##*"$s"*}" != "$in" ]; do
        chop="${in%%"$s"*}"
        out="${out}${chop}$r"
        in="${in#*"$s"}"
    done
    printf -- '%s' "${out}${in}"
}

# get a systemd-compatible unit name from a path
# (mimics unit_name_from_path_instance())
dev_unit_name() {
    local dev="$1"

    if command -v systemd-escape > /dev/null; then
        case $dev in
            */*) systemd-escape -p -- "$dev" ;;
            *) systemd-escape -- "$dev" ;;
        esac
        return $?
    fi

    if [ "$dev" = "/" ] || [ -z "$dev" ]; then
        printf -- "-"
        return 0
    fi

    dev="${1%%/}"
    dev="${dev##/}"
    # shellcheck disable=SC1003
    dev="$(str_replace "$dev" '\' '\x5c')"
    dev="$(str_replace "$dev" '-' '\x2d')"
    if [ "${dev##.}" != "$dev" ]; then
        dev="\x2e${dev##.}"
    fi
    dev="$(str_replace "$dev" '/' '-')"

    printf -- "%s" "$dev"
}

# wait_for_dev [-n] [-o] <dev> [<timeout>]
#
# Installs a initqueue-finished script,
# which will cause the main loop only to exit,
# if the device <dev> is recognized by the system.
#
# With -o, the device is optional: the main loop waits for it for rd.retry
# seconds, and then continues with a warning. With systemd, the device job
# times out after the same time, unless <timeout> is given. If the device is
# also waited for without -o, it is not optional.
wait_for_dev() {
    local _name
    local _needreload
    local _noreload
    local _optional
    local _timeout
    local _unit
    local _hook
    local _line

    while [ $# -gt 0 ]; do
        case "$1" in
            -n) _noreload=-n ;;
            -o) _optional=1 ;;
            *) break ;;
        esac
        shift
    done

    _name="$(str_replace "$1" '/' '\x2f')"
    _hook="${PREFIX-}$hookdir/initqueue/finished/devexists-${_name}.sh"

    type mark_hostonly > /dev/null 2>&1 && mark_hostonly "$hookdir/initqueue/finished/devexists-${_name}.sh"

    if [ -e "$_hook" ]; then
        _line=""
        read -r _line < "$_hook" || :
        # Only a required wait replaces an optional one.
        { [ "$_line" = "# optional" ] && [ -z "$_optional" ]; } || return 0
        rm -f -- "$_hook" "${PREFIX-}$hookdir/emergency/80-${_name}.sh" \
            "${PREFIX-}/etc/systemd/system/$(dev_unit_name "$1").device.d/timeout.conf"
    fi

    if [ -n "$_optional" ]; then
        {
            echo "# optional"
            printf '[ -e "%s" ] || { initqueue_timed_out && warn "\"%s\" does not exist, continuing without it"; }\n' "$1" "$1"
        } >> "$_hook"
    else
        printf '[ -e "%s" ]\n' "$1" >> "$_hook"
    fi
    {
        printf '[ -e "%s" ] || ' "$1"
        printf 'warn "\"%s\" does not exist"\n' "$1"
    } >> "${PREFIX-}$hookdir/emergency/80-${_name}.sh"

    [ -n "${DRACUT_SYSTEMD-}" ] || return 0
    _unit="$(dev_unit_name "$1").device"

    if ! [ -L "${PREFIX-}/etc/systemd/system/initrd.target.wants/${_unit}" ]; then
        [ -d "${PREFIX-}"/etc/systemd/system/initrd.target.wants ] || mkdir -p "${PREFIX-}"/etc/systemd/system/initrd.target.wants
        ln -s ../"${_unit}" "${PREFIX-}/etc/systemd/system/initrd.target.wants/${_unit}"
        type mark_hostonly > /dev/null 2>&1 && mark_hostonly /etc/systemd/system/initrd.target.wants/"${_unit}"
        _needreload=1
    fi

    if [ -n "$2" ]; then
        _timeout="$2"
    elif [ -n "$_optional" ]; then
        _timeout=$(command -v getarg > /dev/null && getarg rd.retry)
        _timeout=${_timeout:-180}
    else
        _timeout=$(getarg rd.timeout)
    fi
    _timeout=${_timeout:-infinity}

    if ! [ -f "${PREFIX-}/etc/systemd/system/${_unit}.d/timeout.conf" ]; then
        mkdir -p "${PREFIX-}/etc/systemd/system/${_unit}.d"
        {
            echo "[Unit]"
            echo "JobTimeoutSec=$_timeout"
            echo "JobRunningTimeoutSec=$_timeout"
        } > "${PREFIX-}/etc/systemd/system/${_unit}.d/timeout.conf"
        type mark_hostonly > /dev/null 2>&1 && mark_hostonly /etc/systemd/system/"${_unit}".d/timeout.conf
        _needreload=1
    fi

    if [ -z "${PREFIX-}" ] && [ "$_needreload" = 1 ] && [ -z "$_noreload" ]; then
        /sbin/initqueue --onetime --unique --name daemon-reload systemctl daemon-reload
    fi
}

cancel_wait_for_dev() {
    local _name
    _name="$(str_replace "$1" '/' '\x2f')"
    rm -f -- "$hookdir/initqueue/finished/devexists-${_name}.sh"
    rm -f -- "$hookdir/emergency/80-${_name}.sh"
    if [ -n "${DRACUT_SYSTEMD-}" ]; then
        _name=$(dev_unit_name "$1")
        rm -f -- "${PREFIX-}/etc/systemd/system/initrd.target.wants/${_name}.device"
        rm -f -- "${PREFIX-}/etc/systemd/system/${_name}.device.d/timeout.conf"
        /sbin/initqueue --onetime --unique --name daemon-reload systemctl daemon-reload
    fi
}
