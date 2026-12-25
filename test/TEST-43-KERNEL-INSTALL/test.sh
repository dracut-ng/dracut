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

# Run dracut without an output file and check where it puts the initrd. /boot and
# /etc/kernel are bind mounted in a private mount namespace to not touch the host.
# Usage: check_entry_token <content of entry-token file> <KERNEL_INSTALL_ENTRY_TOKEN>
#                          <expected directory> [<dracut option>...]
# The array boot_dirs contains the directories to create in /boot.
check_entry_token() {
    local token_file_content="$1" token_env="$2" expected="$3"
    shift 3
    local dir="$TESTDIR"/entry-token

    rm -rf "$dir"
    # "Default" makes dracut use that name instead of the machine-id
    mkdir -p "$dir"/etc-kernel "$dir"/boot/loader/entries "${boot_dirs[@]/#/"$dir"/boot/}"
    printf "%s" "$token_file_content" > "$dir"/etc-kernel/entry-token

    # shellcheck disable=SC2016
    KERNEL_INSTALL_ENTRY_TOKEN="$token_env" unshare -m sh -c '
        mount --bind "$1"/boot /boot && mount --bind "$1"/etc-kernel /etc/kernel && shift && exec "$@"
    ' sh "$dir" "$DRACUT" --tmpdir "$TESTDIR" -m base --no-kernel --kver "$KVERSION" -f "$@"

    if [[ ! -s "$dir/boot/$expected/$KVERSION/initrd" ]]; then
        echo "Error: dracut did not create /boot/$expected/$KVERSION/initrd, found:" >&2
        find "$dir"/boot -type f >&2
        return 1
    fi
    rm -rf "$dir"
}

# runs in a subshell to limit the trap to this function
test_entry_token() (
    local boot_dirs=({Default,file-token,env-token}/"$KVERSION")

    # The bind mounts need existing directories, remove them again if they were missing.
    local dir created=()
    trap '[[ ${#created[@]} -eq 0 ]] || rmdir "${created[@]}"' EXIT
    for dir in /boot /etc/kernel; do
        [[ -d $dir ]] && continue
        mkdir "$dir"
        created+=("$dir")
    done

    check_entry_token $'file-token\n' "" file-token
    check_entry_token $'file-token\n' env-token env-token
    # an empty entry token is ignored
    check_entry_token "" "" Default
    check_entry_token $'\n' "" Default
    # the environment variable describes the host and is ignored with --sysroot
    ln -sfn / "$TESTDIR"/sysroot
    check_entry_token $'file-token\n' env-token file-token --sysroot "$TESTDIR"/sysroot

    # kernels installed before the entry token was set stay in the machine-id directory
    boot_dirs=(Default/"$KVERSION")
    check_entry_token $'file-token\n' "" Default
    boot_dirs+=(file-token)
    check_entry_token $'file-token\n' "" Default
    check_entry_token $'file-token\n' "" Default --sysroot "$TESTDIR"/sysroot
)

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

    test_entry_token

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
