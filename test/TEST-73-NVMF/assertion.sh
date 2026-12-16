#!/bin/sh
set -eu

# required binaries:

check_rootfs_mount() {
    local dev mountpoint rootdev='<not found>'
    while read -r dev mountpoint _; do
        [ "$mountpoint" = "/" ] || continue
        rootdev="$dev"
    done < /proc/mounts

    case "$rootdev" in
        /dev/nvme*) ;;
        *)
            echo "root mount not on NVMe: $rootdev" >> /run/failed
            ;;
    esac
}

check_rootfs_mount
