#!/bin/sh
set -eu

# required binaries:

get_cmdline_value() {
    local tok
    read -r cmdline < /proc/cmdline
    for tok in $cmdline; do
        case "$tok" in
            "$1"=*)
                printf '%s\n' "${tok#"$1"=}"
                return 0
                ;;
        esac
    done
}

check_rootfs_mount() {
    local expected_fstype="$1"
    local expected_opts="$2"
    local dev fstype mountpoint opts
    local rootdev='<not found>' rootfstype='<not found>' rootopts='<not found>'
    while read -r dev mountpoint fstype opts _; do
        [ "$mountpoint" = "/" ] || continue
        rootdev="$dev"
        rootfstype="$fstype"
        rootopts="$opts"
    done < /proc/mounts

    if [ "$rootfstype" != "$expected_fstype" ]; then
        echo "Wrong file system type of $rootdev: '$rootfstype' != '$expected_fstype'" >> /run/failed
    fi
    case ",$rootopts," in
        *",$expected_opts,"*) ;;
        *)
            echo "Bad file system opts of $rootdev: '$rootopts' != '$expected_opts'" >> /run/failed
            ;;
    esac
}

check_rootfs_mount "$(get_cmdline_value test.fstype)" "$(get_cmdline_value test.fsopt)"
