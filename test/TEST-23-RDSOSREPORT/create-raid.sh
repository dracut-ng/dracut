#!/bin/sh

trap 'poweroff -f' EXIT
set -e

# The disks are empty, so the two halves of the mirror are already in sync.
mdadm --create /dev/md0 --run --assume-clean --level=1 --metadata=1.2 --raid-devices=2 \
    /dev/disk/by-id/scsi-0QEMU_QEMU_HARDDISK_disk[12]
udevadm settle
mdadm --stop /dev/md0

echo "dracut-raid-created" | dd oflag=direct of=/dev/disk/by-id/scsi-0QEMU_QEMU_HARDDISK_marker status=none
sync
exit 0
