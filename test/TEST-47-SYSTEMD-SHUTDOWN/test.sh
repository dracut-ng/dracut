#!/usr/bin/env bash
set -eu
# shellcheck disable=SC2034
TEST_DESCRIPTION="restore initramfs on shutdown and switch to exitrd with systemd"

test_check() {
    require_binaries_for_test systemctl || return 1
    # dracut-initramfs-restore uses 3cpio or dracut-extractinitrd (which calls cpio)
    command -v 3cpio &> /dev/null || require_binaries_for_test dracut-extractinitrd cpio
}

test_run() {
    declare -a disk_args=()
    qemu_add_drive disk_args "$TESTDIR"/marker.img marker
    qemu_add_drive disk_args "$TESTDIR"/root.img root

    test_marker_reset
    # retain_initrd keeps the initramfs available as /sys/firmware/initrd
    # test-init arms the watchdog and nobody feeds it during shutdown. Raise its
    # timeout since unpacking the initramfs can take a while without KVM.
    # The initramfs is unpacked into /run (tmpfs), so give the VM more memory.
    MEMORY=2048 "$testdir"/run-qemu \
        "${disk_args[@]}" \
        -append "root=LABEL=dracut retain_initrd i6300esb.heartbeat=300 $TEST_KERNEL_CMDLINE" \
        -initrd "$TESTDIR"/initramfs.testing

    # test-init made it to the root filesystem
    test_marker_check
    # the shutdown hook ran in the exitrd unpacked by dracut-initramfs-restore
    test_marker_check dracut-shutdown-success
}

# install dracut-shutdown.service and its dependencies into the root filesystem
install_dracut_shutdown() {
    local rootdir="$1"
    local restore="$PKGLIBDIR/dracut-initramfs-restore"
    [ -e "$restore" ] || restore="$PKGLIBDIR/dracut-initramfs-restore.sh"

    export DRACUT_NO_XATTR=1
    # shellcheck disable=SC2034  # used by the inst_* functions
    local initdir="$rootdir"
    inst_multiple sh mount uname rm
    # decompressors for the initramfs (the compression depends on the distribution config)
    inst_multiple -o bzip2 gzip lz4 lzop xz zstd
    if command -v 3cpio &> /dev/null; then
        inst_multiple 3cpio
    else
        inst_multiple dracut-extractinitrd cpio
    fi
    inst_script "$restore" /usr/lib/dracut/dracut-initramfs-restore
    inst_simple "$PKGLIBDIR/modules.d/77dracut-systemd/dracut-shutdown.service" \
        /usr/lib/systemd/system/dracut-shutdown.service
    mkdir -p "$rootdir"/usr/lib/systemd/system/sysinit.target.wants
    ln -sfn ../dracut-shutdown.service "$rootdir"/usr/lib/systemd/system/sysinit.target.wants/dracut-shutdown.service

    # log to the console since there is no journald in the root filesystem
    mkdir -p "$rootdir"/etc/systemd/system/dracut-shutdown.service.d
    cat > "$rootdir"/etc/systemd/system/dracut-shutdown.service.d/console.conf << EOT
[Service]
StandardOutput=tty
StandardError=tty
EOT
    unset DRACUT_NO_XATTR
}

test_setup() {
    local rootdir="$TESTDIR/rootfs"

    build_client_rootfs "$rootdir"
    install_dracut_shutdown "$rootdir"
    build_ext4_image "$rootdir" "$TESTDIR"/root.img dracut

    test_dracut \
        -a "dracut-systemd shutdown" \
        -I "dd sync" \
        -i ./need-shutdown.sh /usr/lib/dracut/hooks/pre-pivot/99-need-shutdown.sh \
        -i ./shutdown-marker.sh /usr/lib/dracut/hooks/shutdown/99-shutdown-marker.sh
}

# shellcheck disable=SC1090
. "$testdir"/test-functions
