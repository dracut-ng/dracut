#!/usr/bin/env bash
set -eu
# shellcheck disable=SC2034
TEST_DESCRIPTION="boot a kdump and a kexec kernel with a strict hostonly busybox initramfs"

# Uncomment this to debug failures
#DEBUGFAIL="rd.debug rd.shell"

# The crash kernel and the generic initramfs have to fit into the reserved memory
export MEMORY=2048
CRASHKERNEL=512M

test_check() {
    require_binaries_for_test busybox kexec
}

client_run() {
    local mode=$1

    client_test_start "$mode"

    declare -a disk_args=()
    qemu_add_drive disk_args "$TESTDIR"/marker.img marker
    qemu_add_drive disk_args "$TESTDIR"/root.img root

    test_marker_reset
    "$testdir"/run-qemu -nic none \
        "${disk_args[@]}" \
        -append "root=LABEL=dracut crashkernel=$CRASHKERNEL test.kexec=$mode $TEST_KERNEL_CMDLINE" \
        -initrd "$TESTDIR"/initramfs.testing

    if ! test_marker_check; then
        client_test_end "FAILED - MISSING MARKER"
        return 1
    fi

    if ! test_marker_check "$mode-booted"; then
        client_test_end "FAILED - $mode KERNEL NOT BOOTED"
        return 1
    fi

    client_test_end
}

test_run() {
    # shellcheck source=./dracut-functions.sh
    . "$PKGLIBDIR"/dracut-functions.sh

    local kver
    kver=$(determine_kernel_version "$TESTDIR"/initramfs.testing)

    # kexec -p needs either the kexec_file_load syscall or /proc/kcore. Some
    # kernels (e.g. Alpine) have neither of them, and can only do a regular
    # kexec.
    if check_kernel_config CONFIG_KEXEC_FILE "$kver" || check_kernel_config CONFIG_PROC_KCORE "$kver"; then
        client_run kdump
    else
        echo "CLIENT TEST: kdump [SKIPPED] (kernel has neither CONFIG_KEXEC_FILE nor CONFIG_PROC_KCORE)"
    fi
    client_run kexec
}

test_setup() {
    # shellcheck source=./dracut-functions.sh
    . "$PKGLIBDIR"/dracut-functions.sh

    build_client_rootfs "$TESTDIR/rootfs" ./assertion.sh

    # kdump initramfs images are usually built in strict hostonly mode with
    # busybox, to make them fit into the reserved memory. Strict hostonly mode
    # only installs the drivers for the file systems of the host, so add ext4
    # for the root file system of the test.
    #
    # The busybox modprobe applet on Void Linux cannot load zstd compressed
    # kernel modules (see
    # https://github.com/void-linux/void-packages/issues/62317), so use
    # modprobe from the host there.
    local busybox_links=""
    if (. /etc/os-release && [[ ${ID-} == void ]]); then
        busybox_links="$(busybox --list-full | grep -vE '(^|/)modprobe$')"
    fi
    DRACUT_MODULE_BUSYBOX_LINKS="$busybox_links" \
        test_dracut --hostonly --hostonly-mode strict --add busybox --add-drivers ext4

    # The first kernel loads the same kernel and initramfs from the rootfs
    KVERSION=$(determine_kernel_version "$TESTDIR"/initramfs.testing)
    mkdir -p "$TESTDIR"/rootfs/boot
    cp "$(determine_kernel_image "$KVERSION")" "$TESTDIR"/rootfs/boot/vmlinuz
    cp "$TESTDIR"/initramfs.testing "$TESTDIR"/rootfs/boot/initramfs.img

    build_ext4_image "$TESTDIR/rootfs" "$TESTDIR"/root.img dracut
}

# shellcheck disable=SC1090
. "$testdir"/test-functions
