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
    mkdir -p "$BOOT_ROOT/$TOKEN/$KVERSION" "$BOOT_ROOT/loader/entries"
    kernel-install add "$KVERSION" "$KIMAGE"
    if [[ ! -e "$BOOT_ROOT/$TOKEN/$KVERSION"/initrd ]]; then
        echo "Error: kernel-install failed to create $BOOT_ROOT/$TOKEN/$KVERSION/initrd" >&2
        return 1
    fi

    # test with a custom entry token different from machine-id
    CUSTOM_TOKEN="custom-entry-token"
    mkdir -p "$BOOT_ROOT/$CUSTOM_TOKEN/$KVERSION"
    kernel-install add --entry-token "literal:$CUSTOM_TOKEN" "$KVERSION" "$KIMAGE"
    if [[ ! -e "$BOOT_ROOT/$CUSTOM_TOKEN/0-rescue/initrd" ]]; then
        echo "Error: kernel-install failed to create rescue initrd with custom entry token at $BOOT_ROOT/$CUSTOM_TOKEN/0-rescue/initrd" >&2
        return 1
    fi
    # the loader entry must use the entry token, not the machine-id
    if [[ ! -e "$BOOT_ROOT/loader/entries/$CUSTOM_TOKEN-0-rescue.conf" ]]; then
        echo "Error: rescue loader entry not created at entry-token path $BOOT_ROOT/loader/entries/$CUSTOM_TOKEN-0-rescue.conf" >&2
        return 1
    fi
    if ! grep -q "^linux */$CUSTOM_TOKEN/0-rescue/linux" "$BOOT_ROOT/loader/entries/$CUSTOM_TOKEN-0-rescue.conf"; then
        echo "Error: rescue loader entry does not point to $CUSTOM_TOKEN/0-rescue/linux" >&2
        return 1
    fi

    # With layout=uki, there is no entry directory for a rescue image. The plugin
    # must do nothing instead of failing, which would leave the kernel without a
    # UKI. A placeholder is enough here, so ukify is not needed.
    UKI_TOKEN="uki-entry-token"
    mkdir -p "$TESTDIR"/kernel-uki "$BOOT_ROOT"/EFI/Linux
    printf "layout=uki\ninitrd_generator=dracut\nuki_generator=placeholder\n" > "$TESTDIR"/kernel-uki/install.conf
    cat > "$TESTDIR"/kernel-uki/50-placeholder.install << 'EOF'
#!/bin/sh
[ "$1" != "add" ] || echo placeholder > "$KERNEL_INSTALL_STAGING_AREA"/uki.efi
EOF
    chmod +x "$TESTDIR"/kernel-uki/50-placeholder.install
    plugin_dir=/usr/lib/kernel/install.d
    KERNEL_INSTALL_CONF_ROOT="$TESTDIR"/kernel-uki \
        KERNEL_INSTALL_PLUGINS="$TESTDIR/kernel-uki/50-placeholder.install $plugin_dir/51-dracut-rescue.install $plugin_dir/90-uki-copy.install" \
        kernel-install add --entry-token "literal:$UKI_TOKEN" "$KVERSION" "$KIMAGE" || :
    if [[ ! -e "$BOOT_ROOT/EFI/Linux/$UKI_TOKEN-$KVERSION.efi" ]]; then
        echo "Error: kernel-install did not install the UKI with layout=uki and a rescue image enabled" >&2
        return 1
    fi
}

# shellcheck disable=SC1090
. "$testdir"/test-functions
