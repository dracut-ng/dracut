#!/bin/sh
set -eu

# required binaries: dnsmasq exportfs grep ip mkdir mount nfsdcld pidof poweroff rpc.idmapd rpc.mountd rpc.nfsd rpcbind sleep tcpdump
# debug binaries: rpcdebug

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
export PS1='nfstest-server:\w\$ '
: > /dev/watchdog
echo "made it to the NFS server rootfs!"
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

linkup() {
    wait_for_if_link "$1" 2> /dev/null && ip link set "$1" up 2> /dev/null && wait_for_if_up "$1" 2> /dev/null
}

wait_for_if_link enx525400123456

ip addr add 192.168.50.1/24 dev enx525400123456
ip addr add 192.168.50.2/24 dev enx525400123456
ip addr add 192.168.50.3/24 dev enx525400123456
linkup enx525400123456

: > /dev/watchdog
mkdir /nfs/nfs3-4
mount --bind /nfs/client /nfs/nfs3-4
: > /dev/watchdog
mkdir -p /nfs/ip/192.168.50.101
mount --bind /nfs/client /nfs/ip/192.168.50.101
: > /dev/watchdog
mkdir -p /nfs/tftpboot/nfs4-4
mount --bind /nfs/client /nfs/tftpboot/nfs4-4
: > /dev/watchdog
mount -t rpc_pipefs sunrpc /var/lib/nfs/rpc_pipefs
: > /dev/watchdog
[ -x /sbin/portmap ] && portmap
: > /dev/watchdog
mkdir -p /run/rpcbind
rpcbind
: > /dev/watchdog
command -v rpcdebug > /dev/null && rpcdebug -m rpc -s all && rpcdebug -m nfsd -s all
: > /dev/watchdog
mount -t nfsd nfsd /proc/fs/nfsd
: > /dev/watchdog
exportfs -r
: > /dev/watchdog
nfsdcld
: > /dev/watchdog
rpc.nfsd
: > /dev/watchdog
rpc.mountd
: > /dev/watchdog
[ -z "$(pidof rpc.idmapd)" ] && rpc.idmapd
: > /dev/watchdog
exportfs -r
: > /dev/watchdog
dnsmasq
: > /dev/watchdog
exportfs -s
# tcpdump is a workaround for https://github.com/dracut-ng/dracut/issues/2283
tcpdump -Z root -i enx525400123456 -n port 67 or port 68 &
echo "Serving NFS mounts"
while pidof dnsmasq && pidof nfsdcld && pidof rpc.idmapd && pidof rpc.mountd && pidof rpcbind; do
    : > /dev/watchdog
    sleep 10
done
mount -n -o remount,ro /
