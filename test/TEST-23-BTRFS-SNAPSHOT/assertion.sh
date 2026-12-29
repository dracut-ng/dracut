#!/bin/sh
set -eu

# required binaries: cat grep mkdir mount umount

disk=/dev/disk/by-id/scsi-0QEMU_QEMU_HARDDISK_root

if grep -q 'test.expect=overlay' /proc/cmdline; then
    if ! grep -q "^LiveOS_rootfs / overlay " /proc/mounts; then
        echo "root filesystem is not an overlay" >> /run/failed
    fi
    if ! grep -q " /run/rootfsbase btrfs .*subvol=/@snapshot" /proc/mounts; then
        echo "read-only snapshot is not the lower layer of the overlay" >> /run/failed
    fi
    if ! echo > /test-overlay-write; then
        echo "overlay is not writable" >> /run/failed
    fi
    # other subvolumes (e.g. /home) still have to be mountable read-write
    mkdir -p /home
    if mount -t btrfs -o subvol=@home,rw "$disk" /home; then
        if ! echo > /home/test-write; then
            echo "@home subvolume is not writable" >> /run/failed
        fi
        umount /home
    else
        echo "failed to mount @home subvolume read-write" >> /run/failed
    fi
else
    if grep -q " overlay " /proc/mounts; then
        echo "overlay filesystem found in /proc/mounts" >> /run/failed
    fi
fi

if [ -s /run/failed ]; then
    {
        echo ">>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>> /proc/mounts >>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>"
        cat /proc/mounts
        echo "<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<< /proc/mounts <<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<"
    } >> /run/failed
fi
