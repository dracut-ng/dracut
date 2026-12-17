#!/usr/bin/env bash
set -eu

[ -z "${USE_NETWORK-}" ] && USE_NETWORK="network"

# shellcheck disable=SC2034
TEST_DESCRIPTION="root filesystem on NVMe over TCP with $USE_NETWORK"

# Uncomment this to debug failures
#DEBUGFAIL="rd.shell rd.break rd.debug systemd.log_target=console loglevel=7 systemd.log_level=debug"
#SERVER_DEBUG="rd.debug loglevel=7"
#SERIAL="tcp:127.0.0.1:9999"

NVMF_HOSTNQN="nqn.2014-08.org.nvmexpress:uuid:3f1d5c2e-8a4b-4e6f-9c1d-2b7a0e5f4d31"
NVMF_HOSTID="3f1d5c2e-8a4b-4e6f-9c1d-2b7a0e5f4d31"

test_check() {
    require_binaries_for_test nvme jq dnsmasq
    # e.g. the Alpine linux-virt kernel lacks the NVMe/TCP host driver
    require_kernel_modules_for_test nvme_tcp
}

run_server() {
    # Start server first
    echo "NVMF TEST SETUP: Starting DHCP/NVMe-oF target"

    declare -a disk_args=()
    qemu_add_drive disk_args "$TESTDIR"/root.img root
    qemu_add_drive disk_args "$TESTDIR"/server.img serverroot

    "$testdir"/run-qemu \
        "${disk_args[@]}" \
        -serial "${SERIAL:-"file:./server${TEST_RUN_ID:+-$TEST_RUN_ID}.log"}" \
        -device virtio-net-pci,netdev=lan0,mac=52:54:00:12:34:56 \
        -netdev dgram,id=lan0,local.type=inet,local.host=localhost,local.port=60730,remote.type=inet,remote.host=localhost,remote.port=60731 \
        -append "panic=1 oops=panic softlockup_panic=1 systemd.crash_reboot quiet rd.driver.pre=nvmet,nvmet_tcp root=/dev/disk/by-id/scsi-0QEMU_QEMU_HARDDISK_serverroot rootfstype=ext4 rw systemd.journald.forward_to_console=1 ${SERVER_DEBUG-}" \
        -pidfile "$TESTDIR"/server.pid -daemonize \
        -initrd "$TESTDIR"/initramfs.server
    chmod 644 "$TESTDIR"/server.pid

    if ! [[ ${SERIAL-} ]]; then
        wait_for_server_startup "./server${TEST_RUN_ID:+-$TEST_RUN_ID}.log"
    else
        echo Sleeping 10 seconds to give the server a head start
        sleep 10
    fi
}

client_test() {
    local test_name="$1"
    local cmdline="$2"
    local acpitable_file="${3-}"

    client_test_start "$test_name"

    declare -a disk_args=()
    qemu_add_drive disk_args "$TESTDIR"/marker.img marker

    test_marker_reset
    "$testdir"/run-qemu \
        "${disk_args[@]}" \
        -device virtio-net-pci,netdev=lan0,mac=52:54:00:12:34:00 \
        -netdev dgram,id=lan0,local.type=inet,local.host=localhost,local.port=60731,remote.type=inet,remote.host=localhost,remote.port=60730 \
        ${acpitable_file:+-acpitable "file=${acpitable_file}"} \
        -append "$TEST_KERNEL_CMDLINE $cmdline ro" \
        -initrd "$TESTDIR"/initramfs.testing

    if ! test_marker_check; then
        client_test_end "FAILED - MISSING MARKER"
        return 1
    fi

    client_test_end
}

client_run() {
    local hostargs="rd.nvmf.hostnqn=$NVMF_HOSTNQN rd.nvmf.hostid=$NVMF_HOSTID"

    client_test "NVMF rd.nvmf.discover=tcp,IP,,port ip=dhcp" \
        "root=LABEL=nvmfroot rd.nvmf.discover=tcp,192.168.50.1,,4420 ip=dhcp $hostargs"

    client_test "NVMF rd.nvmf.discover=tcp,IP (default port) ip=dhcp" \
        "root=LABEL=nvmfroot rd.nvmf.discover=tcp,192.168.50.1 ip=dhcp $hostargs"

    # The NBFT provides the network configuration, the host identity and
    # the subsystem, like the iBFT in TEST-70-ISCSI.
    if "$testdir"/run-qemu --supports -acpitable; then
        client_test "NVMF NBFT static IP" \
            "root=LABEL=nvmfroot" "nbft-static.table"

        client_test "NVMF NBFT DHCP" \
            "root=LABEL=nvmfroot" "nbft-dhcp.table"
    else
        echo "CLIENT TEST: NVMF NBFT [SKIPPED]"
    fi
}

test_run() {
    if ! run_server; then
        echo "Failed to start server" 1>&2
        return 1
    fi
    client_run
}

make_client_rootfs() {
    build_client_rootfs "$TESTDIR/client-rootfs" ./assertion.sh
    build_ext4_image "$TESTDIR/client-rootfs" "$TESTDIR"/root.img nvmfroot
    rm -fr "$TESTDIR"/client-rootfs
}

make_server_rootfs() {
    rm -fr "$TESTDIR"/server-rootfs
    build_rootfs_base "$TESTDIR"/server-rootfs

    binaries=$(sed -n "s/^# required binaries: \(.*\)/\1/p" ./server-init.sh)
    # shellcheck disable=SC2086
    inst_multiple $binaries
    inst_script ./server-init.sh /sbin/init

    inst ./dnsmasq.conf /etc/dnsmasq.conf
    echo "root:x:0:0:root:/root:/bin/sh" > "$initdir/etc/passwd"
    echo "root:x:0:" > "$initdir/etc/group"

    build_ext4_image "$TESTDIR/server-rootfs" "$TESTDIR"/server.img dracut
    rm -fr "$TESTDIR"/server-rootfs
}

test_setup() {
    make_client_rootfs
    make_server_rootfs

    test_dracut \
        --no-hostonly \
        -a "watchdog nvmf ${USE_NETWORK}" \
        -i "./client.link" "/etc/systemd/network/01-client.link"

    call_dracut -N \
        --add-confdir test \
        -a "$USE_NETWORK ${SERVER_DEBUG:+debug}" \
        --add-drivers "nvmet nvmet_tcp" \
        -i "./server.link" "/etc/systemd/network/01-server.link" \
        -i "./wait-if-server.sh" "/usr/lib/dracut/hooks/pre-mount/99-wait-if-server.sh" \
        -f "$TESTDIR"/initramfs.server
}

test_cleanup() {
    stop_server
}

# shellcheck disable=SC1090
. "$testdir"/test-functions
