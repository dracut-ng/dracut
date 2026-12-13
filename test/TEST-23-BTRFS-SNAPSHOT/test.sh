#!/usr/bin/env bash
# CI variants: hostonlystrict omitsystemd
set -eu

# shellcheck disable=SC2034
TEST_DESCRIPTION="boot a read-only btrfs snapshot with a tmpfs overlay (rd.overlay.snapshot)"

# Uncomment this to debug failures
#DEBUGFAIL="rd.shell rd.break"

test_check() {
    require_binaries_for_test mkfs.btrfs btrfs
}

client_run() {
    local test_name="$1"
    shift
    local client_opts="$*"

    client_test_start "$test_name"

    declare -a disk_args=()
    qemu_add_drive disk_args "$TESTDIR"/marker.img marker
    qemu_add_drive disk_args "$TESTDIR"/root.btrfs root

    test_marker_reset
    "$testdir"/run-qemu \
        "${disk_args[@]}" \
        -append "root=LABEL=dracut $TEST_KERNEL_CMDLINE $client_opts" \
        -initrd "$TESTDIR"/initramfs.testing

    if ! test_marker_check; then
        client_test_end "FAILED"
        return 1
    fi

    client_test_end
}

test_run() {
    client_run "writable subvolume" "rootflags=subvol=@ rd.overlay.snapshot test.expect=none"
    client_run "read-only snapshot" "rootflags=subvol=@snapshot rd.overlay.snapshot test.expect=overlay"
    client_run "read-only snapshot without opt-in" "rootflags=subvol=@snapshot test.expect=none"
    client_run "read-only snapshot, rd.overlay=0" "rootflags=subvol=@snapshot rd.overlay.snapshot rd.overlay=0 test.expect=none"
}

make_test_rootfs() {
    # Create what will eventually be our root filesystem onto an overlay
    build_client_rootfs "$TESTDIR/overlay/source" ./assertion.sh

    # create an initramfs that will create the target root filesystem.
    # We do it this way so that we do not risk trashing the host mdraid
    # devices, volume groups, encrypted partitions, etc.
    call_dracut -i "$TESTDIR"/overlay / \
        --add-confdir test-makeroot \
        -I "mkfs.btrfs btrfs" \
        -i ./create-root.sh /usr/lib/dracut/hooks/initqueue/01-create-root.sh \
        -f "$TESTDIR"/initramfs.makeroot

    # Create the blank file to use as a root filesystem
    declare -a disk_args=()
    qemu_add_drive disk_args "$TESTDIR"/marker.img marker 1
    qemu_add_drive disk_args "$TESTDIR"/root.btrfs root 1

    # Invoke KVM and/or QEMU to actually create the target filesystem.
    "$testdir"/run-qemu \
        "${disk_args[@]}" \
        -append "root=/dev/dracut/root quiet" \
        -initrd "$TESTDIR"/initramfs.makeroot
    rm -rf "$TESTDIR"/overlay

    if ! test_marker_check dracut-root-block-created; then
        echo "Could not create root filesystem"
        return 1
    fi
}

test_setup() {
    make_test_rootfs
    test_dracut --add "btrfs overlayfs"
}

# shellcheck disable=SC1090
. "$testdir"/test-functions
