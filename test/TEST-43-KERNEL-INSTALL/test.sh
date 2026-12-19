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

    # using kernell-install to invoke dracut
    mkdir -p "$BOOT_ROOT/$TOKEN/$KVERSION" "$BOOT_ROOT/loader/entries" "$BOOT_ROOT/$TOKEN/0-rescue/loader/entries"
    kernel-install add "$KVERSION" "$KIMAGE"
    if [[ ! -e "$BOOT_ROOT/$TOKEN/$KVERSION"/initrd ]]; then
        echo "Error: kernel-install failed to create $BOOT_ROOT/$TOKEN/$KVERSION/initrd" >&2
        return 1
    fi

    # layout=other: 90-dracut-direct-initrd.install installs the initrd as
    # /boot/initramfs-<version>.img; bind mount a test directory over /boot in
    # a private mount namespace to not touch the host /boot
    local direct_boot="$TESTDIR"/direct-boot
    local direct_initrd="$direct_boot/initramfs-$KVERSION.img"
    mkdir -p "$TESTDIR"/kernel-other "$direct_boot" /boot
    printf "layout=other\ninitrd_generator=dracut\nuki_generator=none\n" > "$TESTDIR"/kernel-other/install.conf

    # the kernel image may be in /boot (e.g. on Debian and Ubuntu), which is
    # hidden by the bind mount below
    local direct_kimage="$TESTDIR"/vmlinuz-direct
    cp "$KIMAGE" "$direct_kimage"

    kernel_install_other() {
        # shellcheck disable=SC2016
        KERNEL_INSTALL_CONF_ROOT="$TESTDIR"/kernel-other \
            KERNEL_INSTALL_PLUGINS="${basedir}/install.d/50-dracut.install ${basedir}/install.d/90-dracut-direct-initrd.install" \
            unshare -m sh -c 'mount --bind "$1" /boot && shift && exec kernel-install "$@"' sh "$direct_boot" "$@"
    }

    kernel_install_other add "$KVERSION" "$direct_kimage"
    if [[ ! -s $direct_initrd ]]; then
        echo "Error: kernel-install failed to create $direct_initrd" >&2
        return 1
    fi
    if [[ "$(stat -c %a "$direct_initrd")" != 600 ]]; then
        echo "Error: $direct_initrd has mode $(stat -c %a "$direct_initrd"), expected 600" >&2
        return 1
    fi

    kernel_install_other remove "$KVERSION"
    if [[ -e $direct_initrd ]]; then
        echo "Error: kernel-install failed to remove $direct_initrd" >&2
        return 1
    fi
}

# shellcheck disable=SC1090
. "$testdir"/test-functions
