#!/usr/bin/env bash
set -eu

# shellcheck disable=SC2034
TEST_DESCRIPTION="root filesystem on a dm-verity device set up from /etc/veritytab with systemd"

# Uncomment this to debug failures
#DEBUGFAIL="systemd.show_status=1 systemd.log_level=debug"

test_check() {
    require_binaries_for_test veritysetup || return 1

    if [[ ! -x /usr/lib/systemd/systemd-veritysetup ]]; then
        echo "Test needs systemd-veritysetup... Skipping"
        return 1
    fi
}

test_run() {
    declare -a disk_args=()
    qemu_add_drive disk_args "$TESTDIR"/marker.img marker
    qemu_add_drive disk_args "$TESTDIR"/root.img root
    qemu_add_drive disk_args "$TESTDIR"/root-hash.img roothash

    test_marker_reset
    "$testdir"/run-qemu \
        "${disk_args[@]}" \
        -append "root=/dev/mapper/root ro systemd.default_device_timeout_sec=0 $TEST_KERNEL_CMDLINE" \
        -initrd "$TESTDIR"/initramfs.testing

    test_marker_check
}

test_setup() {
    local roothash

    # Create plain root filesystem
    build_client_rootfs "$TESTDIR/rootfs" "$PWD/assertion.sh"

    # Create an ext4 image with the rootfs
    build_ext4_image "$TESTDIR/rootfs" "$TESTDIR/root.img" dracut

    # Protect the root filesystem image with dm-verity. The data block size
    # becomes the logical block size of the verity device, which must not be
    # larger than the ext4 block size (1024 bytes for small images).
    rm -f "$TESTDIR/root-hash.img"
    roothash=$(veritysetup format --data-block-size=1024 \
        "$TESTDIR/root.img" "$TESTDIR/root-hash.img" \
        | sed -n 's/^Root hash:[[:space:]]*//p')
    if [[ -z $roothash ]]; then
        echo "Error: could not determine the dm-verity root hash" >&2
        return 1
    fi

    mkdir -p "$TESTDIR/overlay/etc"
    echo "root /dev/disk/by-id/scsi-0QEMU_QEMU_HARDDISK_root /dev/disk/by-id/scsi-0QEMU_QEMU_HARDDISK_roothash $roothash" \
        > "$TESTDIR/overlay/etc/veritytab"

    test_dracut \
        --no-hostonly-cmdline \
        -a "systemd-veritysetup"

    if ! lsinitrd "$TESTDIR"/initramfs.testing etc/veritytab | grep -q "^root "; then
        echo "Error: /etc/veritytab should have been included in the initramfs" >&2
        return 1
    fi
}

# shellcheck disable=SC1090
. "$testdir"/test-functions
