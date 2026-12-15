#!/bin/sh
set -eu

# required binaries:

check_rootfs_mount() {
    local expected_fstype="$1"
    local dev fstype mountpoint rootdev='<not found>' rootfstype='<not found>'
    while read -r dev mountpoint fstype _; do
        [ "$mountpoint" = "/" ] || continue
        rootdev="$dev"
        rootfstype="$fstype"
    done < /proc/mounts

    if [ "$rootfstype" != "$expected_fstype" ]; then
        echo "Wrong file system type of $rootdev: '$rootfstype' != '$expected_fstype'" >> /run/failed
    fi
}

check_rootfs_mount ext4
