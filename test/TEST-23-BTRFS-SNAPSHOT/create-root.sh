#!/bin/sh

trap 'poweroff -f' EXIT
set -e

disk=/dev/disk/by-id/scsi-0QEMU_QEMU_HARDDISK_root

modprobe btrfs || :
mkfs.btrfs -q -L dracut "$disk"
btrfs device scan "$disk"
mkdir -p /root
mount -t btrfs "$disk" /root
# typical layout: root and /home on separate subvolumes
btrfs subvolume create /root/@
btrfs subvolume create /root/@home
cp -a -t /root/@ /source/*
mkdir -p /root/@/run /root/@/home
btrfs filesystem sync /root
# read-only snapshot of the root subvolume, like snapper or timeshift create
btrfs subvolume snapshot -r /root/@ /root/@snapshot
umount /root
echo "dracut-root-block-created" | dd oflag=direct of=/dev/disk/by-id/scsi-0QEMU_QEMU_HARDDISK_marker status=none
sync
exit 0
