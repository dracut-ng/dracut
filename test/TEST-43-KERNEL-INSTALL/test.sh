#!/usr/bin/env bash
set -eu
# shellcheck disable=SC2034
TEST_DESCRIPTION="kernel-install with root filesystem on ext4 filesystem"

# Uncomment this to debug failures
#DEBUGFAIL="rd.debug rd.shell"

test_check() {
    require_binaries_for_test kernel-install
}

test_run() {
    declare -a disk_args=()
    qemu_add_drive disk_args "$TESTDIR"/marker.img marker
    qemu_add_drive disk_args "$TESTDIR"/root.img root

    test_marker_reset
    "$testdir"/run-qemu \
        "${disk_args[@]}" \
        -append "root=LABEL=dracut $TEST_KERNEL_CMDLINE" \
        -initrd "$BOOT_ROOT/$TOKEN/$KVERSION"/initrd
    test_marker_check

    # rescue (non-hostonly) boot
    test_marker_reset
    "$testdir"/run-qemu \
        "${disk_args[@]}" \
        -append "root=LABEL=dracut $TEST_KERNEL_CMDLINE" \
        -initrd "$BOOT_ROOT/$TOKEN"/0-rescue/initrd
    test_marker_check
}

# Run dracut without an output file, with the ESP mounted on /boot/efi and the
# kernel missing in /boot. Uses a private mount namespace to not touch the host.
# Usage: check_esp_output <expected initrd directory, empty if dracut should fail>
#                         [<directory to create in the ESP>...]
check_esp_output() {
    # shellcheck disable=SC2016
    unshare -m bash -euc '
        dracut="$1" tmpdir="$2" kversion="$3" expected="$4"
        shift 4

        if mountpoint -q /efi; then umount /efi; fi
        mount -t tmpfs tmpfs /boot
        mkdir /boot/efi
        mount -t tmpfs tmpfs /boot/efi
        for dir in "$@"; do mkdir -p "/boot/efi/$dir"; done

        ret=0
        "$dracut" --tmpdir "$tmpdir" -m base --no-kernel --kver "$kversion" -f || ret=$?
        # the name of the initrd in /boot depends on the distribution
        found=$(find /boot -type f -exec dirname {} \;)
        if [[ $found != "$expected" ]] || [[ $expected && $ret -ne 0 ]] || [[ ! $expected && $ret -eq 0 ]]; then
            echo "Error: dracut exited with $ret and created an initrd in \"$found\" instead of \"$expected\"" >&2
            exit 1
        fi
    ' bash "$DRACUT" "$TESTDIR" "$KVERSION" "$@"
}

test_esp_output() {
    mkdir -p /boot

    # ESP not used for boot entries, e.g. with GRUB
    check_esp_output /boot
    # "Default" makes dracut use that name instead of the machine-id
    check_esp_output "/boot/efi/Default/$KVERSION" "Default/$KVERSION"
    # systemd-boot without a directory for the kernel
    check_esp_output "" loader/entries
}

test_setup() {
    # shellcheck source=./dracut-functions.sh
    . "$PKGLIBDIR"/dracut-functions.sh

    # create root filesystem
    # shellcheck disable=SC2153
    call_dracut --tmpdir "$TESTDIR" \
        --add-confdir test-root \
        -f "$TESTDIR"/initramfs.root

    KVERSION=$(determine_kernel_version "$TESTDIR"/initramfs.root)
    KIMAGE=$(determine_kernel_image "$KVERSION")

    build_ext4_image "$TESTDIR"/dracut.*/initramfs/ "$TESTDIR"/root.img dracut

    mkdir -p /run/kernel /run/initramfs/dracut.conf.d
    printf "layout=bls\ninitrd_generator=dracut\nuki_generator=none\n" >> /run/kernel/install.conf

    # enable test dracut config
    cp "${basedir}"/dracut.conf.d/test/*.conf /run/initramfs/dracut.conf.d/

    # enable rescue boot config
    cp "${basedir}"/dracut.conf.d/rescue/*.conf /run/initramfs/dracut.conf.d/

    test_esp_output

    # using kernell-install to invoke dracut
    mkdir -p "$BOOT_ROOT/$TOKEN/$KVERSION" "$BOOT_ROOT/loader/entries" "$BOOT_ROOT/$TOKEN/0-rescue/loader/entries"
    kernel-install add "$KVERSION" "$KIMAGE"
    if [[ ! -e "$BOOT_ROOT/$TOKEN/$KVERSION"/initrd ]]; then
        echo "Error: kernel-install failed to create $BOOT_ROOT/$TOKEN/$KVERSION/initrd" >&2
        return 1
    fi
}

# shellcheck disable=SC1090
. "$testdir"/test-functions
