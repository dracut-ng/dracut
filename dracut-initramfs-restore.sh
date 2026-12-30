#!/bin/sh

set -e

# do some sanity checks first
[ -e /run/initramfs/bin/sh ] && exit 0
[ -e /run/initramfs/.need_shutdown ] || exit 0

# SIGTERM signal is received upon forced shutdown: ignore the signal
# We want to remain alive to be able to trap unpacking errors to avoid
# switching root to an incompletely unpacked initramfs
trap 'echo "Received SIGTERM signal, ignoring!" >&2' TERM

KERNEL_VERSION="$(uname -r)"

find_initrd_for_kernel_version() {
    local kernel_version="$1"
    local base_path f initrd machine_id entry_token="" token

    if [ -d /efi/Default ] || [ -d /boot/Default ] || [ -d /boot/efi/Default ]; then
        machine_id="Default"
    elif [ -s /etc/machine-id ]; then
        read -r machine_id < /etc/machine-id
        [ "$machine_id" = "uninitialized" ] && machine_id="Default"
    else
        machine_id="Default"
    fi

    if [ -f /etc/kernel/entry-token ]; then
        read -r entry_token < /etc/kernel/entry-token || :
    fi

    for token in "$entry_token" "$machine_id"; do
        [ -n "$token" ] || continue
        for base_path in /efi /boot /boot/efi; do
            initrd="${base_path}/${token}/${kernel_version}/initrd"
            if [ -f "$initrd" ]; then
                echo "$initrd"
                return
            fi
        done
    done

    if [ -f "/lib/modules/${kernel_version}/initrd" ]; then
        echo "/lib/modules/${kernel_version}/initrd"
    elif [ -f "/boot/initramfs-${kernel_version}.img" ]; then
        echo "/boot/initramfs-${kernel_version}.img"
    else
        for f in /boot/initr*"${kernel_version}"*; do
            if [ -e "${f}" ]; then
                echo "${f}"
                return
            fi
        done
    fi
}

extract_initrd() {
    local initrd="$1"
    if command -v 3cpio > /dev/null; then
        3cpio --extract --force "$initrd"
    else
        dracut-extractinitrd "$initrd"
    fi
}

mount -o ro /boot > /dev/null 2>&1 || :

if [ -n "${INITRD_IMG-}" ]; then
    if [ -r "${INITRD_IMG}" ]; then
        IMG="${INITRD_IMG}"
    else
        echo "INITRD_IMG=${INITRD_IMG} is not readable!"
        exit 1
    fi
elif [ -r /sys/firmware/initrd ]; then
    # the kernel retained the initramfs it was booted with (retain_initrd)
    IMG=/sys/firmware/initrd
else
    IMG=$(find_initrd_for_kernel_version "$KERNEL_VERSION")
    if [ -z "$IMG" ]; then
        if [ -f /boot/initramfs-linux.img ]; then
            IMG="/boot/initramfs-linux.img"
        elif [ -f /boot/initrd.img ]; then
            IMG="/boot/initrd.img"
        elif [ -f /initrd.img ]; then
            IMG="/initrd.img"
        else
            echo "No initramfs image found to restore!"
            exit 1
        fi
    fi
fi

cd /run/initramfs

if ! extract_initrd "$IMG"; then
    # something failed, so we clean up
    echo "Unpacking of $IMG to /run/initramfs failed" >&2
    rm -f -- /run/initramfs/shutdown
    exit 1
fi
rm -f -- .need_shutdown

if [ -f squashfs-root.img ]; then
    if ! unsquashfs -no-xattrs -f -d . squashfs-root.img > /dev/null; then
        echo "Squash module is enabled for this initramfs but failed to unpack squash-root.img" >&2
        rm -f -- /run/initramfs/shutdown
        exit 1
    fi
elif [ -f erofs-root.img ]; then
    if ! fsck.erofs --extract=. --overwrite erofs-root.img > /dev/null; then
        echo "Squash module is enabled for this initramfs but failed to unpack erofs-root.img" >&2
        rm -f -- /run/initramfs/shutdown
        exit 1
    fi
fi

if grep -qs -w selinux /sys/kernel/security/lsm \
    && [ -e /etc/selinux/config ] && [ -x /usr/sbin/setfiles ]; then
    . /etc/selinux/config
    if [ "$SELINUX" != "disabled" ] && [ -n "$SELINUXTYPE" ]; then
        /usr/sbin/setfiles -v -r /run/initramfs /etc/selinux/"${SELINUXTYPE}"/contexts/files/file_contexts /run/initramfs > /dev/null
    fi
fi

exit 0
