#!/usr/bin/env bash
set -eu

[ -z "${USE_NETWORK-}" ] && USE_NETWORK="network"

# shellcheck disable=SC2034
TEST_DESCRIPTION="root filesystem on NVMe/TCP exported by systemd-storagetm with $USE_NETWORK"

HOSTID=f4d2a5c8-2b1e-4c5a-9d6f-0e3b7a1c8d42
HOSTNQN=nqn.2014-08.org.nvmexpress:uuid:$HOSTID

test_check() {
    require_binaries_for_test /usr/lib/systemd/systemd-storagetm nvme jq
}

# Boot the target VM into storage target mode. systemd-storagetm exports all
# block devices of the VM, i.e. the root filesystem image, via NVMe/TCP.
run_target() {
    local target_log="./server${TEST_RUN_ID:+-$TEST_RUN_ID}.log"

    echo "STORAGETM TEST SETUP: Starting the storage target"

    declare -a disk_args=()
    qemu_add_drive disk_args "$TESTDIR"/root.img root

    rm -f "$target_log"
    "$testdir"/run-qemu \
        "${disk_args[@]}" \
        -serial "file:$target_log" \
        -device virtio-net-pci,netdev=lan0,mac=52:54:00:12:34:56 \
        -netdev dgram,id=lan0,local.type=inet,local.host=localhost,local.port=60740,remote.type=inet,remote.host=localhost,remote.port=60741 \
        -append "panic=1 oops=panic softlockup_panic=1 systemd.crash_reboot rd.systemd.unit=storage-target-mode.target ip=192.168.50.1:::255.255.255.0::lan0:off" \
        -pidfile "$TESTDIR"/server.pid -daemonize \
        -initrd "$TESTDIR"/initramfs.target
    chmod 644 "$TESTDIR"/server.pid

    wait_for_target_listening "$target_log"
}

# Wait until systemd-storagetm listens for NVMe/TCP connections and store its
# TCP port in $TESTDIR/target.port. systemd-storagetm does not use the
# well-known port 4420, but picks a random one, which it prints as:
#   NVMe-TCP: ... Listening on ipv4 (port <port>)
# The target QEMU is daemonized and therefore not covered by the QEMU timeout
# of run-qemu, so give up after $QEMU_TIMEOUT seconds. The default is 2 minutes
# with KVM, to fail before the CI job is cancelled, and 20 minutes without KVM.
# On failure print the log of the target, since nothing else shows it.
wait_for_target_listening() {
    local target_log="$1"
    local server_pid deadline timeout=1200 port=

    # same check as in run-qemu
    if [[ -z ${NO_KVM-} && -c /dev/kvm && -r /dev/kvm && -w /dev/kvm ]]; then
        timeout=120
    fi

    server_pid=$(cat "$TESTDIR"/server.pid)
    deadline=$((SECONDS + ${QEMU_TIMEOUT-$timeout}))

    echo "Waiting for systemd-storagetm to listen"
    while :; do
        port=$(sed -n 's/.*NVMe-TCP: .*Listening on ipv4 (port \([0-9]\+\)).*/\1/p' "$target_log" 2> /dev/null | head -n 1)
        [[ $port ]] && break
        if ! test -f "/proc/$server_pid/status"; then
            cat "$target_log" >&2 || :
            echo "Error: Target QEMU process $server_pid is gone. Please check the log of the target above." >&2
            return 1
        fi
        if ((SECONDS >= deadline)); then
            cat "$target_log" >&2 || :
            echo "Error: systemd-storagetm did not start listening in time. Please check the log of the target above." >&2
            return 1
        fi
        sleep 1
    done

    echo "systemd-storagetm listens on port $port"
    echo "$port" > "$TESTDIR"/target.port
}

client_test() {
    local test_name="$1"
    shift

    client_test_start "$test_name"

    declare -a disk_args=()
    qemu_add_drive disk_args "$TESTDIR"/marker.img marker

    test_marker_reset
    "$testdir"/run-qemu \
        "${disk_args[@]}" \
        -device virtio-net-pci,netdev=lan0,mac=52:54:00:12:34:00 \
        -netdev dgram,id=lan0,local.type=inet,local.host=localhost,local.port=60741,remote.type=inet,remote.host=localhost,remote.port=60740 \
        -append "$TEST_KERNEL_CMDLINE $* ro" \
        -initrd "$TESTDIR"/initramfs.testing

    if ! test_marker_check; then
        client_test_end "FAILED - MISSING MARKER"
        return 1
    fi

    client_test_end
}

test_run() {
    local port

    if ! run_target; then
        echo "Failed to start the storage target" >&2
        return 1
    fi
    read -r port < "$TESTDIR"/target.port

    client_test "NVMe/TCP root via rd.nvmf.discover" \
        "root=LABEL=dracut" \
        "ip=192.168.50.101:::255.255.255.0::lan0:off" \
        "rd.nvmf.discover=tcp,192.168.50.1,,$port" \
        "rd.nvmf.hostnqn=$HOSTNQN" \
        "rd.nvmf.hostid=$HOSTID"
}

test_setup() {
    build_client_rootfs "$TESTDIR/rootfs" ./assertion.sh
    build_ext4_image "$TESTDIR/rootfs" "$TESTDIR"/root.img dracut
    rm -rf -- "$TESTDIR"/rootfs

    # The storage target: an initramfs that boots into storage target mode
    call_dracut -N \
        --add-confdir test \
        -a "systemd-storagetm" \
        -i ./target.link /etc/systemd/network/01-target.link \
        -f "$TESTDIR"/initramfs.target

    # The client: an initramfs that mounts its root filesystem via NVMe/TCP
    test_dracut \
        --no-hostonly \
        -a "nvmf $USE_NETWORK" \
        -i ./client.link /etc/systemd/network/01-client.link
}

test_cleanup() {
    stop_server
}

# shellcheck disable=SC1090
. "$testdir"/test-functions
