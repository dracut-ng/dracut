#!/bin/sh
set -eu

# required binaries: cat

# Verify that the root filesystem was mounted from an NVMe/TCP namespace
# exported by systemd-storagetm, and not from any other block device.
while read -r dev mountpoint _; do
    [ "$mountpoint" = / ] && break
done < /proc/self/mounts

case "$dev" in
    /dev/nvme*) ;;
    *)
        echo "root filesystem is on $dev, expected an NVMe namespace" >> /run/failed
        exit 0
        ;;
esac

transport=
for ctrl in /sys/class/nvme/nvme*; do
    [ -e "$ctrl/transport" ] || continue
    transport=$(cat "$ctrl/transport")
    [ "$transport" = tcp ] && break
done

if [ "$transport" != tcp ]; then
    echo "no NVMe controller with the tcp transport found" >> /run/failed
    exit 0
fi

echo "root filesystem $dev is on NVMe/TCP"
