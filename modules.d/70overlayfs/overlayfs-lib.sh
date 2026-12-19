#!/bin/sh

command -v getarg > /dev/null || . /lib/dracut-lib.sh

# Fetch non-boolean value for rd.overlay or fall back to rd.live.overlay
get_rd_overlay() {
    local overlay

    overlay=$(getarg rd.overlay)
    case $overlay in
        0 | no | off | "" | 1)
            overlay=$(getarg rd.live.overlay) || return 1
            warn "Kernel command line option 'rd.live.overlay' is deprecated, use 'rd.overlay' instead."
            ;;
    esac
    echo "$overlay"
}

# Check if the root filesystem is a read-only snapshot (currently btrfs only)
root_is_ro_snapshot() {
    local _fstype="" _mnt _fs

    ismounted "$NEWROOT" || return 1

    while read -r _ _mnt _fs _ || [ -n "$_mnt" ]; do
        [ "$_mnt" = "$NEWROOT" ] && _fstype="$_fs"
    done < /proc/self/mounts

    case "$_fstype" in
        btrfs)
            command -v btrfs > /dev/null || return 1
            [ "$(btrfs property get -t subvol "$NEWROOT" ro 2> /dev/null)" = "ro=true" ]
            ;;
        *)
            return 1
            ;;
    esac
}
