#!/bin/sh

echo 'Generating "/run/initramfs/rdsosreport.txt"'

[ -d /run/initramfs ] || mkdir -p /run/initramfs

exec > /run/initramfs/rdsosreport.txt 2>&1

PWFILTER='s/\(ftp:\/\/.*\):.*@/\1:*******@/g;s/\(cifs:\/\/.*\):.*@/\1:*******@/g;s/cifspass=[^ ]*/cifspass=*******/g;s/iscsi:.*@/iscsi:******@/g;s/rd.iscsi.password=[^ ]*/rd.iscsi.password=******/g;s/rd.iscsi.in.password=[^ ]*/rd.iscsi.in.password=******/g'
set -x
cat /lib/dracut/dracut-*

echo "/proc/cmdline"
sed -e "$PWFILTER" /proc/cmdline

cat /proc/modules

if [ -f /etc/cmdline ]; then
    echo "/etc/cmdline"
    sed -e "$PWFILTER" /etc/cmdline
fi

for _i in /etc/cmdline.d/*.conf; do
    [ -f "$_i" ] || break
    echo "$_i"
    sed -e "$PWFILTER" "$_i"
done

cat /proc/self/mountinfo
cat /proc/mounts

cat /proc/partitions
blkid
command -v udevadm > /dev/null 2> /dev/null && udevadm info --export-db

ls -l /dev/disk/by*

for _i in /etc/conf.d/*.conf; do
    [ -f "$_i" ] || break
    echo "$_i"
    sed -e "$PWFILTER" "$_i"
done

if command -v lvm > /dev/null 2> /dev/null; then
    lvm pvdisplay
    lvm vgdisplay
    lvm lvdisplay
fi

command -v dmsetup > /dev/null 2> /dev/null && dmsetup ls --tree

cat /proc/mdstat

if command -v mdadm > /dev/null 2> /dev/null; then
    for _i in /sys/block/md*/md; do
        [ -d "$_i" ] || break
        _i=${_i%/md}
        mdadm --detail "/dev/${_i##*/}"
    done
    # also show the RAID members that were not assembled
    for _type in linux_raid_member isw_raid_member ddf_raid_member; do
        for _i in $(blkid -t TYPE="$_type" -o device); do
            mdadm --examine "$_i"
        done
    done
fi

# udev rules that were generated from the kernel command line
for _i in /etc/udev/rules.d/*.rules; do
    [ -f "$_i" ] || break
    echo "$_i"
    sed -e "$PWFILTER" "$_i"
done

# remaining initqueue jobs and the conditions that dracut waits for
for _i in "${hookdir:-/var/lib/dracut/hooks}"/initqueue/*.sh \
    "${hookdir:-/var/lib/dracut/hooks}"/initqueue/*/*.sh; do
    [ -f "$_i" ] || continue
    echo "$_i"
    sed -e "$PWFILTER" "$_i"
done

# locations of the LUKS key files, not the keys
if [ -f /tmp/luks.keys ]; then
    echo "/tmp/luks.keys"
    sed -e "$PWFILTER" /tmp/luks.keys
fi

command -v ip > /dev/null 2> /dev/null && ip addr

if command -v journalctl > /dev/null 2> /dev/null; then
    journalctl -ab --no-pager -o short-monotonic | sed -e "$PWFILTER"
else
    dmesg | sed -e "$PWFILTER"
    if [ -f /run/initramfs/init.log ]; then
        echo "/run/initramfs/init.log"
        sed -e "$PWFILTER" /run/initramfs/init.log
    fi
fi
