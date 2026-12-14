#!/bin/sh
set -eu

# required binaries: dnsmasq grep ip mount pidof poweroff sleep tgtadm tgtd

export PATH=/usr/sbin:/usr/bin:/sbin:/bin

# shellcheck disable=SC2317,SC2329  # called via EXIT trap
_poweroff() {
    local exit_code="$?"

    set +x
    [ "$exit_code" -eq 0 ] || echo "Error: $0 failed with exit code $exit_code."
    echo "Powering down."

    poweroff -f
}

trap _poweroff EXIT

# switch_root from busybox does not move /proc, /sys and /dev to the new root
[ -e /proc/self/mounts ] || mount -t proc -o nosuid,noexec,nodev proc /proc
grep -q '^sysfs /sys sysfs' /proc/self/mounts \
    || mount -t sysfs -o nosuid,noexec,nodev sysfs /sys
grep -q '^devtmpfs /dev devtmpfs' /proc/self/mounts \
    || mount -t devtmpfs -o mode=755,noexec,nosuid,strictatime devtmpfs /dev

exec < /dev/console > /dev/console 2>&1
set -x
export TERM=linux
export PS1='server:\w\$ '
echo "made it to the iSCSI multi server rootfs!"
echo server > /proc/sys/kernel/hostname

# Wait for the interface enx<MAC> to appear. server.link names it after its MAC
# address, but only systemd-udevd applies .link files. Rename the interface
# with that MAC address otherwise (e.g. with eudev).
wait_for_if_link() {
    local cnt=0
    local addr_file a b c d e f dev
    while [ $cnt -lt 600 ]; do
        ip -o link show dev "$1" > /dev/null 2>&1 && return 0
        for addr_file in /sys/class/net/*/address; do
            [ -r "$addr_file" ] || continue
            IFS=: read -r a b c d e f < "$addr_file"
            [ "enx$a$b$c$d$e$f" = "$1" ] || continue
            dev="${addr_file%/address}"
            dev="${dev##*/}"
            ip link set dev "$dev" name "$1" && return 0
        done
        sleep 0.1
        cnt=$((cnt + 1))
    done
    return 1
}

wait_for_if_up() {
    local cnt=0
    local li
    while [ $cnt -lt 200 ]; do
        li=$(ip -o link show up dev "$1")
        [ -n "$li" ] && return 0
        sleep 0.1
        cnt=$((cnt + 1))
    done
    return 1
}

wait_for_route_ok() {
    local cnt=0
    while [ $cnt -lt 200 ]; do
        li=$(ip route show)
        [ -n "$li" ] && [ -z "${li##*"$1"*}" ] && return 0
        sleep 0.1
        cnt=$((cnt + 1))
    done
    return 1
}

wait_for_tgtd_startup() {
    local cnt=0
    while [ $cnt -lt 200 ]; do
        tgtadm --mode target --op show && return 0
        sleep 0.1
        cnt=$((cnt + 1))
    done
    return 1
}

linkup() {
    wait_for_if_link "$1" 2> /dev/null && ip link set "$1" up 2> /dev/null && wait_for_if_up "$1" 2> /dev/null
}

wait_for_if_link enx525400123456
wait_for_if_link enx525400123457

ip addr add 192.168.50.1/24 dev enx525400123456
linkup enx525400123456

ip addr add 192.168.51.1/24 dev enx525400123457
linkup enx525400123457

dnsmasq

tgtd
wait_for_tgtd_startup
tgtadm --lld iscsi --mode target --op new --tid 1 --targetname iqn.2009-06.dracut:target0
tgtadm --lld iscsi --mode target --op new --tid 2 --targetname iqn.2009-06.dracut:target1
tgtadm --lld iscsi --mode target --op new --tid 3 --targetname iqn.2009-06.dracut:target2
tgtadm --lld iscsi --mode logicalunit --op new --tid 1 --lun 1 -b /dev/disk/by-id/scsi-0QEMU_QEMU_HARDDISK_singleroot
tgtadm --lld iscsi --mode logicalunit --op new --tid 2 --lun 2 -b /dev/disk/by-id/scsi-0QEMU_QEMU_HARDDISK_raid0-1
tgtadm --lld iscsi --mode logicalunit --op new --tid 3 --lun 3 -b /dev/disk/by-id/scsi-0QEMU_QEMU_HARDDISK_raid0-2
tgtadm --lld iscsi --mode target --op bind --tid 1 -I 192.168.50.101
tgtadm --lld iscsi --mode target --op bind --tid 2 -I 192.168.51.101
tgtadm --lld iscsi --mode target --op bind --tid 3 -I 192.168.50.101

# Wait forever for the VM to die
echo "Serving iSCSI"
while pidof tgtd > /dev/null; do
    : > /dev/watchdog
    sleep 1
done
mount -n -o remount,ro /
