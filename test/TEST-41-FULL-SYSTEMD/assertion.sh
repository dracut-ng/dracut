#!/bin/sh

# required binaries: ls

# The coredump created in the initramfs (see coredump.sh) must survive switch_root.
for f in /run/initramfs/systemd/coredump/core.*; do
    [ -e "$f" ] && exit 0
done

echo "coredump from the initramfs not found in /run/initramfs/systemd/coredump" >> /run/failed
ls -la /run/initramfs/systemd /run/initramfs/systemd/coredump >> /run/failed 2>&1 || :
