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

# kexec -p needs either the kexec_file_load syscall or /proc/kcore. Some kernels
# (e.g. Alpine) have neither of them, and can only do a regular kexec.
kernel_supports_kdump() (
    # check_kernel_config is not safe for set -u
    set +u
    check_kernel_config CONFIG_KEXEC_FILE || check_kernel_config CONFIG_PROC_KCORE
)

test_run() {
    # shellcheck source=./dracut-functions.sh
    . "$PKGLIBDIR"/dracut-functions.sh

    # used by check_kernel_config
    local kernel
    # shellcheck disable=SC2034
    kernel=$(determine_kernel_version "$TESTDIR"/initramfs.testing)

    if kernel_supports_kdump; then
        client_run kdump || return 1
    else
        echo "CLIENT TEST: kdump [SKIPPED] (kernel has neither CONFIG_KEXEC_FILE nor CONFIG_PROC_KCORE)"
    fi
    client_run kexec || return 1
}

# Extract a section of a PE file, e.g. the .linux section of a kernel image
# wrapped in systemd-stub. Returns 1 if the file has no such section.
extract_pe_section() {
    local src=$1 name=$2 dst=$3
    local pe nsec optsz sec i vsize rsize roff

    [[ "$(dd if="$src" bs=1 count=2 status=none)" == MZ ]] || return 1
    pe=$(od -A n -t u4 -j 60 -N 4 "$src" | tr -d ' ')
    [[ "$(dd if="$src" bs=1 skip="$pe" count=2 status=none)" == PE ]] || return 1
    nsec=$(od -A n -t u2 -j $((pe + 6)) -N 2 "$src" | tr -d ' ')
    optsz=$(od -A n -t u2 -j $((pe + 20)) -N 2 "$src" | tr -d ' ')
    sec=$((pe + 24 + optsz))
    for ((i = 0; i < nsec; i++, sec += 40)); do
        [[ "$(dd if="$src" bs=1 skip="$sec" count=8 status=none | tr -d '\0')" == "$name" ]] || continue
        read -r vsize _ rsize roff < <(od -A n -t u4 -j $((sec + 8)) -N 16 "$src")
        ((vsize > 0 && vsize < rsize)) && rsize=$vsize
        tail -c +$((roff + 1)) "$src" | head -c "$rsize" > "$dst"
        return 0
    done
    return 1
}

# Copy the kernel image for kexec. A kernel image wrapped in systemd-stub
# (e.g. Ubuntu on arm64) is extracted from its .linux section. A gzip
# compressed image and an EFI zboot image (e.g. Fedora on arm64) are unpacked,
# because kexec-tools does not support all of their compressions.
install_kernel_image() {
    local src=$1 dst=$2
    local offset size comp

    if extract_pe_section "$src" .linux "$dst".linux; then
        echo "Extracting .linux section of the systemd-stub kernel image $src"
        install_kernel_image "$dst".linux "$dst"
        rm -f "$dst".linux
        return
    fi

    if [[ "$(od -A n -t x1 -N 2 "$src" | tr -d ' ')" == 1f8b ]]; then
        echo "Unpacking gzip compressed kernel image $src"
        gzip -dc "$src" > "$dst"
        return
    fi

    if [[ "$(dd if="$src" bs=1 skip=4 count=4 status=none | tr -d '\0')" != zimg ]]; then
        cp "$src" "$dst"
        return
    fi

    read -r offset size < <(od -A n -t u4 -j 8 -N 8 "$src")
    comp=$(dd if="$src" bs=1 skip=24 count=8 status=none | tr -d '\0')
    echo "Unpacking $comp compressed EFI zboot kernel image $src"
    head -c $((offset + size)) "$src" | tail -c "$size" \
        | case $comp in
            gzip) gzip -dc ;;
            zstd) zstd -dc ;;
            xz | lzma) xz -dc ;;
            *)
                echo "Unsupported zboot compression: $comp" >&2
                return 1
                ;;
        esac > "$dst"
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
    # The busybox modprobe applet might not support compressed kernel modules
    # (e.g. zstd on Void), so use modprobe from the host to load ext4.
    DRACUT_MODULE_BUSYBOX_LINKS="$(busybox --list-full | grep -vE '(^|/)modprobe$')" \
        test_dracut --hostonly --hostonly-mode strict --add busybox --add-drivers ext4

    # The first kernel loads the same kernel and initramfs from the rootfs
    KVERSION=$(determine_kernel_version "$TESTDIR"/initramfs.testing)
    mkdir -p "$TESTDIR"/rootfs/boot
    install_kernel_image "$(determine_kernel_image "$KVERSION")" "$TESTDIR"/rootfs/boot/vmlinuz
    cp "$TESTDIR"/initramfs.testing "$TESTDIR"/rootfs/boot/initramfs.img

    build_ext4_image "$TESTDIR/rootfs" "$TESTDIR"/root.img dracut
}

# shellcheck disable=SC1090
. "$testdir"/test-functions
