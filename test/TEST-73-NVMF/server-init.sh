#!/bin/sh
set -eu

# required binaries: dnsmasq ip ln mkdir mount mountpoint pidof poweroff sleep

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

exec < /dev/console > /dev/console 2>&1
set -x
export TERM=linux
export PS1='nvmftest-server:\w\$ '
echo "made it to the NVMe-oF server rootfs!"
echo server > /proc/sys/kernel/hostname

wait_for_if_link() {
    local cnt=0
    local li
    while [ $cnt -lt 600 ]; do
        li=$(ip -o link show dev "$1" 2> /dev/null)
        [ -n "$li" ] && return 0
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

linkup() {
    wait_for_if_link "$1" 2> /dev/null && ip link set "$1" up 2> /dev/null && wait_for_if_up "$1" 2> /dev/null
}

wait_for_if_link enx525400123456
ip addr add 192.168.50.1/24 dev enx525400123456
linkup enx525400123456

# The nvmet and nvmet_tcp kernel modules are loaded by the server's initramfs
# (rd.driver.pre), because the server rootfs has no kernel modules.
mountpoint -q /sys/kernel/config || mount -t configfs configfs /sys/kernel/config
nvmet=/sys/kernel/config/nvmet
subsys=$nvmet/subsystems/nqn.2009-06.dracut:root
mkdir "$subsys"
echo 1 > "$subsys"/attr_allow_any_host
mkdir "$subsys"/namespaces/1
echo /dev/disk/by-id/scsi-0QEMU_QEMU_HARDDISK_root > "$subsys"/namespaces/1/device_path
echo 1 > "$subsys"/namespaces/1/enable

port=$nvmet/ports/1
mkdir "$port"
echo tcp > "$port"/addr_trtype
echo ipv4 > "$port"/addr_adrfam
echo 192.168.50.1 > "$port"/addr_traddr
echo 4420 > "$port"/addr_trsvcid
ln -s "$subsys" "$port"/subsystems/

dnsmasq
echo "Serving NVMe-oF disks"
while pidof dnsmasq; do
    echo > /dev/watchdog
    sleep 1
done
mount -n -o remount,ro /
