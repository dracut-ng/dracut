#!/bin/sh
set -eu

# required binaries: cat grep

if grep -q 'test.expect=snapshot' /proc/cmdline; then
    if ! grep -q " / btrfs .*subvol=/snapshot-root" /proc/mounts; then
        echo "root filesystem is not the snapshot-root subvolume" >> /run/failed
    fi
    if ! grep -q " /usr btrfs rw,.*subvol=/usr" /proc/mounts; then
        echo "/usr subvolume is not mounted read-write" >> /run/failed
    fi
fi

if [ -s /run/failed ]; then
    {
        echo ">>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>> /proc/mounts >>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>"
        cat /proc/mounts
        echo "<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<< /proc/mounts <<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<"
    } >> /run/failed
fi
