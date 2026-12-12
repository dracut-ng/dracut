#!/bin/sh
set -eu

# required binaries: dd kexec sed sync

# The test runs in two stages within one VM run:
#  1. The first kernel loads the kernel and the dracut initramfs from /boot
#     with kexec and then either crashes (kdump) or executes it (kexec).
#  2. The second kernel boots with the same dracut initramfs into this rootfs.
#     test-init writes the success marker only if this script exits with 0.

marker=/dev/disk/by-id/scsi-0QEMU_QEMU_HARDDISK_marker

# Record which kernel booted behind the success marker written by test-init
write_marker() {
    echo "$1" | dd oflag=direct seek=1 bs=512 status=none of="$marker"
    sync "$marker"
}

read -r cmdline < /proc/cmdline

case " $cmdline " in
    *" test.kexec=kdump-booted "*)
        echo "booted into the kdump kernel"
        if [ ! -e /proc/vmcore ]; then
            echo "/proc/vmcore is missing" >&2
            exit 1
        fi
        # /proc/vmcore is an ELF core file: "\177ELF"
        magic=$(dd if=/proc/vmcore bs=1 skip=1 count=3 status=none)
        if [ "$magic" != ELF ]; then
            echo "/proc/vmcore is not an ELF file" >&2
            exit 1
        fi
        echo "kdump: /proc/vmcore is a valid ELF core file"
        write_marker kdump-booted
        exit 0
        ;;
    *" test.kexec=kexec-booted "*)
        echo "booted into the kexec kernel"
        if [ -e /proc/vmcore ]; then
            echo "/proc/vmcore must not exist after a regular kexec" >&2
            exit 1
        fi
        write_marker kexec-booted
        exit 0
        ;;
    *" test.kexec=kdump "*)
        mode=kdump
        ;;
    *" test.kexec=kexec "*)
        mode=kexec
        ;;
    *)
        echo "test.kexec= is missing on the kernel command line" >&2
        exit 1
        ;;
esac

# Reuse the command line of the first kernel, without crashkernel= and with
# the stage of the test replaced.
append=$(echo "$cmdline" | sed \
    -e 's/crashkernel=[^ ]*//g' \
    -e "s/test\.kexec=$mode/test.kexec=$mode-booted/")

# Disarm the hardware watchdog (magic close). It survives kexec, and nothing
# pets it until the second kernel reaches the rootfs, which is too slow
# without KVM.
printf V > /dev/watchdog || :

if [ "$mode" = kdump ]; then
    # see the kernel documentation in admin-guide/kdump/kdump.rst
    kexec -p /boot/vmlinuz --initrd=/boot/initramfs.img \
        --append="$append irqpoll nr_cpus=1 reset_devices"
    read -r loaded < /sys/kernel/kexec_crash_loaded
    if [ "$loaded" != 1 ]; then
        echo "kexec -p did not load the crash kernel" >&2
        exit 1
    fi
    echo "crash kernel loaded, triggering a kernel crash"
    sync
    echo 1 > /proc/sys/kernel/sysrq
    echo c > /proc/sysrq-trigger
else
    # earlycon shows how far the second kernel gets, if it hangs before its
    # console is set up
    kexec -l /boot/vmlinuz --initrd=/boot/initramfs.img --append="$append earlycon"
    read -r loaded < /sys/kernel/kexec_loaded
    if [ "$loaded" != 1 ]; then
        echo "kexec -l did not load the kernel" >&2
        exit 1
    fi
    echo "kernel loaded, executing it"
    sync
    kexec -e
fi

echo "still running the first kernel after $mode" >&2
exit 1
