#!/bin/sh
# Emergency hook: hand the report over to the test and power off.

# With systemd, the report is generated before the emergency hooks run,
# without systemd it is generated after them.
[ -s /run/initramfs/rdsosreport.txt ] || rdsosreport

dd if=/run/initramfs/rdsosreport.txt of=/dev/disk/by-id/scsi-0QEMU_QEMU_HARDDISK_report bs=1M status=none
echo "dracut-rdsosreport-saved" | dd oflag=direct of=/dev/disk/by-id/scsi-0QEMU_QEMU_HARDDISK_marker status=none
sync
poweroff -f
