#!/bin/sh
# executed in the exitrd: write a marker behind the one written by test-init
echo "dracut-shutdown-success" | dd of=/dev/disk/by-id/scsi-0QEMU_QEMU_HARDDISK_marker bs=512 seek=1 conv=sync oflag=direct status=none
sync /dev/disk/by-id/scsi-0QEMU_QEMU_HARDDISK_marker
