#!/usr/bin/env bash
set -eu

# shellcheck disable=SC2034
TEST_DESCRIPTION="UEFI boot (ukify, kernel-install)"

# Uncomment this to debug failures
#DEBUGFAIL="rd.debug rd.shell"

# UEFI removable media boot path for the target architecture
efi_boot_file() {
    case "${DRACUT_ARCH:-$(uname -m)}" in
        x86_64) echo BOOTX64.EFI ;;
        i?86) echo BOOTIA32.EFI ;;
        aarch64) echo BOOTAA64.EFI ;;
        riscv64) echo BOOTRISCV64.EFI ;;
    esac
}

test_check() {
    require_binaries_for_test mksquashfs

    local arch=${DRACUT_ARCH:-$(uname -m)}
    if [[ ! ${arch} =~ ^(x86_64|i.86|aarch64|riscv64)$ ]]; then
        echo "Architecture '$arch' not supported to create a UEFI executable... Skipping" >&2
        return 1
    fi

    if ! "$testdir"/run-qemu --check-uefi; then
        echo "No UEFI firmware (for QEMU) found" >&2
        return 1
    fi
}

client_run() {
    local test_name="$1"

    client_test_start "$test_name"

    declare -a disk_args=()
    qemu_add_drive disk_args "$TESTDIR"/marker.img marker
    qemu_add_drive disk_args "$TESTDIR"/squashfs.img root

    test_marker_reset
    "$testdir"/run-qemu "${disk_args[@]}" -net none \
        -drive file=fat:rw:"$TESTDIR"/ESP,format=vvfat,label=EFI
    test_marker_check
}

# Boot from the ESP of a GPT disk that also has a discoverable root partition
client_run_gpt() {
    local test_name="$1"
    local disk="$2"

    client_test_start "$test_name"

    declare -a disk_args=()
    qemu_add_drive disk_args "$TESTDIR"/marker.img marker
    qemu_add_drive disk_args "$disk" root

    test_marker_reset
    "$testdir"/run-qemu "${disk_args[@]}" -net none
    if ! test_marker_check; then
        client_test_end "FAILED"
        return 1
    fi
    client_test_end
}

test_run() {
    client_run "UEFI with UKI and squashfs root"

    if [[ -e "$TESTDIR"/gpt-root.img ]]; then
        if [[ -e "$TESTDIR"/gpt-dps.img ]]; then
            # https://github.com/dracutdevs/dracut/issues/2590
            client_run_gpt "UEFI from a GPT disk with the root partition found by DPS, without root=" \
                "$TESTDIR"/gpt-dps.img
        else
            echo "CLIENT TEST: GPT disk without root= [SKIPPED] (needs systemd-gpt-auto-generator)"
        fi
        # https://github.com/dracut-ng/dracut/issues/1062
        client_run_gpt "UEFI from a GPT disk with a non-discoverable root partition and root= in the initrd" \
            "$TESTDIR"/gpt-root.img
    else
        echo "CLIENT TEST: GPT disk [SKIPPED] (needs sfdisk, mkfs.vfat, mcopy and mmd)"
    fi
}

# Discoverable Partitions Specification root partition type for the target
# architecture
root_partition_type() {
    case "${DRACUT_ARCH:-$(uname -m)}" in
        x86_64) echo 4f68bce3-e8cd-4db1-96e7-fbcaf984b709 ;;
        i?86) echo 44479540-f297-41b2-9af7-d131d5f0458a ;;
        aarch64) echo b921b045-1df0-41c3-af44-4c6f280d3fae ;;
        riscv64) echo 72ec70a6-cf74-40e6-bd49-4bda08e8f224 ;;
    esac
}

GPT_ROOT_PARTUUID=0c8a7d3e-5f1b-4a62-9e0d-1062b007a0d0

# Create a GPT disk with an ESP that contains the UKI and a partition of the
# given type that contains the squashfs root file system
build_gpt_disk() {
    local uki="$1"
    local disk="$2"
    local root_type="$3"
    local esp_mb root_mb

    esp_mb=$(($(stat -c %s "$uki") / 1048576 + 8))
    ((esp_mb >= 34)) || esp_mb=34
    root_mb=$(($(stat -c %s "$TESTDIR"/squashfs.img) / 1048576 + 1))

    rm -f "$TESTDIR"/esp.img
    truncate -s "${esp_mb}M" "$TESTDIR"/esp.img
    mkfs.vfat -n ESP "$TESTDIR"/esp.img > /dev/null
    mmd -i "$TESTDIR"/esp.img ::/EFI ::/EFI/BOOT
    mcopy -i "$TESTDIR"/esp.img "$uki" ::/EFI/BOOT/"$(efi_boot_file)"

    rm -f "$disk"
    truncate -s "$((esp_mb + root_mb + 2))M" "$disk"
    printf '%s\n' \
        "label: gpt" \
        "start=1MiB, size=${esp_mb}MiB, type=c12a7328-f81f-11d2-ba4b-00a0c93ec93b, name=esp" \
        "size=${root_mb}MiB, type=$root_type, uuid=$GPT_ROOT_PARTUUID, name=root" \
        | sfdisk -q "$disk"
    dd if="$TESTDIR"/esp.img of="$disk" bs=1M seek=1 conv=notrunc status=none
    dd if="$TESTDIR"/squashfs.img of="$disk" bs=1M seek=$((1 + esp_mb)) conv=notrunc status=none
    rm -f "$TESTDIR"/esp.img
}

# Create two GPT disks booting a UKI:
# - without root=, so systemd-gpt-auto-generator finds the root partition
#   according to the Discoverable Partitions Specification
# - with root= only in /etc/cmdline.d of the initrd, as with a hostonly
#   initrd, and not on the kernel command line, so that both dracut's
#   rootfs-generator and systemd-gpt-auto-generator look for the root. The
#   root partition has the generic Linux file system type, so it cannot be
#   discovered, like e.g. a root file system on LVM.
build_gpt_disks() {
    local bin
    for bin in sfdisk mkfs.vfat mcopy mmd; do
        command -v "$bin" > /dev/null || return 0
    done

    # Without root=, only systemd-gpt-auto-generator can find the root
    # rd.shell=0: power off instead of waiting in the emergency shell
    if [[ -x /usr/lib/systemd/system-generators/systemd-gpt-auto-generator ]]; then
        test_dracut \
            --kernel-cmdline "$TEST_KERNEL_CMDLINE rd.shell=0" \
            --add-drivers 'squashfs' \
            --kver "$KVERSION" \
            --kernel-image "$KIMAGE" \
            --uefi \
            "$TESTDIR"/gpt-dps.efi
        build_gpt_disk "$TESTDIR"/gpt-dps.efi "$TESTDIR"/gpt-dps.img "$(root_partition_type)"
    fi

    echo "root=PARTUUID=$GPT_ROOT_PARTUUID" > "$TESTDIR"/20-root.conf
    test_dracut \
        --kernel-cmdline "$TEST_KERNEL_CMDLINE rd.shell=0" \
        --include "$TESTDIR"/20-root.conf /etc/cmdline.d/20-root.conf \
        --add-drivers 'squashfs' \
        --kver "$KVERSION" \
        --kernel-image "$KIMAGE" \
        --uefi \
        "$TESTDIR"/gpt-root.efi
    build_gpt_disk "$TESTDIR"/gpt-root.efi "$TESTDIR"/gpt-root.img \
        0fc63daf-8483-4772-8e79-3d69d8477de4
}

test_setup() {
    # shellcheck source=./dracut-functions.sh
    . "$PKGLIBDIR"/dracut-functions.sh

    # Create what will eventually be our root filesystem
    call_dracut --tmpdir "$TESTDIR" \
        --add-confdir test-root \
        "$TESTDIR"/tmp-initramfs.root

    KVERSION=$(determine_kernel_version "$TESTDIR"/tmp-initramfs.root)
    KIMAGE=$(determine_kernel_image "$KVERSION")

    # Ubuntu wraps the arm64 kernel in the stubble EFI stub, which has base
    # relocations that systemd-stub refuses to load. Use the kernel embedded
    # in its .linux section instead.
    if command -v objcopy &> /dev/null \
        && objcopy -O binary --only-section=.linux "$KIMAGE" "$TESTDIR"/vmlinuz 2> /dev/null \
        && [[ -s "$TESTDIR"/vmlinuz ]]; then
        KIMAGE="$TESTDIR"/vmlinuz
    fi

    # mount point for the ESP, which systemd-gpt-auto-generator mounts when
    # booting from a GPT disk
    for root_dir in "$TESTDIR"/dracut.*/initramfs; do
        [[ -d $root_dir ]] && mkdir -p "$root_dir"/boot
    done
    mksquashfs "$TESTDIR"/dracut.*/initramfs/ "$TESTDIR"/squashfs.img -quiet -no-progress

    mkdir -p "$TESTDIR"/ESP/EFI/BOOT "$TESTDIR"/dracut.conf.d

    build_gpt_disks

    # This is the preferred way to build uki with dracut on a systemd based system
    if command -v kernel-install &> /dev/null \
        && command -v systemctl &> /dev/null \
        && command -v ukify &> /dev/null; then

        echo "Using ukify via kernel-install to create UKI"

        export KERNEL_INSTALL_CONF_ROOT="$TESTDIR"/kernel-install
        mkdir -p "$KERNEL_INSTALL_CONF_ROOT"

        {
            echo 'initrd_generator=dracut'
            echo 'layout=uki'
            echo 'uki_generator=ukify'
        } >> "$KERNEL_INSTALL_CONF_ROOT/install.conf"

        echo "$TEST_KERNEL_CMDLINE root=/dev/disk/by-id/scsi-0QEMU_QEMU_HARDDISK_root" >> "$KERNEL_INSTALL_CONF_ROOT/cmdline"

        # enable test dracut config
        mkdir -p /run/initramfs/dracut.conf.d
        cp "${basedir}"/dracut.conf.d/test/* ./10-uki-virt.conf /run/initramfs/dracut.conf.d/
        echo 'add_drivers+=" squashfs "' >> /run/initramfs/dracut.conf.d/extra.conf

        # using kernell-install to invoke dracut
        mkdir -p "$BOOT_ROOT/$TOKEN/$KVERSION" "$BOOT_ROOT/loader/entries"
        kernel-install add "$KVERSION" "$KIMAGE"

        mv "$TESTDIR"/EFI/Linux/*.efi "$TESTDIR"/ESP/EFI/BOOT/"$(efi_boot_file)"

        return 0
    fi

    # test with the reference uki config when systemd is available
    if command -v systemctl &> /dev/null; then
        cp ./10-uki-virt.conf "$TESTDIR"/dracut.conf.d/

    fi

    echo "Using dracut to create UKI"
    test_dracut \
        --kernel-cmdline "$TEST_KERNEL_CMDLINE root=/dev/disk/by-id/scsi-0QEMU_QEMU_HARDDISK_root" \
        --add-drivers 'squashfs' \
        --kver "$KVERSION" \
        --uefi \
        "$TESTDIR"/ESP/EFI/BOOT/"$(efi_boot_file)"
}

# shellcheck disable=SC1090
. "$testdir"/test-functions
