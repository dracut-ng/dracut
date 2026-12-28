#!/usr/bin/env bash
# CI variants: hostonlystrict omitsystemd
set -eu
# shellcheck disable=SC2034
TEST_DESCRIPTION="content of rdsosreport.txt when the root device on RAID does not show up"

# Uncomment this to debug failures
#DEBUGFAIL="rd.debug"

test_check() {
    require_binaries_for_test mdadm
}

# Boot without a usable root device, so that dracut enters the emergency mode,
# and store the report in $TESTDIR/rdsosreport.txt.
#
# client_run <test name> <number of RAID disks> [<kernel arguments>...]
client_run() {
    local test_name="$1"
    local disks="$2"
    shift 2
    local i

    client_test_start "$test_name"

    declare -a disk_args=()
    qemu_add_drive disk_args "$TESTDIR"/marker.img marker
    qemu_add_drive disk_args "$TESTDIR"/report.img report
    for ((i = 1; i <= disks; i++)); do
        qemu_add_drive disk_args "$TESTDIR/disk-$i.img" "disk$i"
    done

    rm -f "$TESTDIR"/report.img
    truncate -s 64M "$TESTDIR"/report.img
    test_marker_reset

    # Degraded arrays are started after 2/3 of rd.retry at the latest, see
    # TEST-20-STORAGE. The report must not be generated before that.
    "$testdir"/run-qemu -nic none \
        "${disk_args[@]}" \
        -append "$TEST_KERNEL_CMDLINE root=LABEL=does-not-exist rd.retry=45 rd.timeout=50 $*" \
        -initrd "$TESTDIR"/initramfs.testing
    test_marker_check dracut-rdsosreport-saved

    tr -d '\0' < "$TESTDIR"/report.img > "$TESTDIR"/rdsosreport.txt
}

# The report must contain a line that matches the regular expression, exactly
# <count> of them if a count is given.
report_has() {
    local regex="$1"
    local count="${2-}"
    local found

    found=$(grep -c -E -e "$regex" "$TESTDIR"/rdsosreport.txt) || :
    if [[ $found -eq 0 || (-n $count && $found -ne $count) ]]; then
        echo "E: found $found instead of ${count:-any} lines matching '$regex' in rdsosreport.txt" >&2
        return 1
    fi
}

report_lacks() {
    local regex="$1"

    if grep -E -e "$regex" "$TESTDIR"/rdsosreport.txt >&2; then
        echo "E: rdsosreport.txt must not contain '$regex'" >&2
        return 1
    fi
}

test_run() {
    client_run "degraded RAID" 1 "rd.auto=1"
    report_has '^md[0-9]+ : active .*raid1'
    report_has 'blocks .*\[2/1\]'
    client_test_end

    # The members have to be visible, although they were not assembled.
    # None of the passwords may show up, neither from the kernel command line
    # nor from the files that were added in test_setup.
    client_run "RAID off, passwords" 2 "rd.md=0" \
        "cifspass=secret-1" \
        "rd.iscsi.password=secret-2" \
        "rd.iscsi.in.password=secret-3" \
        "test.cifs=cifs://user:secret-10@192.0.2.1/share" \
        "test.ftp=ftp://user:secret-11@192.0.2.1/file" \
        "test.iscsi=iscsi:user:secret-4:inuser:secret-5@192.0.2.1::::iqn.2009-06.dracut:target"
    report_lacks '^md[0-9]+ : '
    report_has '^/dev/sd.*TYPE="linux_raid_member"' 2
    report_has 'test\.cifs=cifs://user:\*+@192\.0\.2\.1'
    report_lacks 'secret-[0-9]'
    client_test_end

    # rd.md=1 is the default and does not enable the assembly on its own.
    # The report must give the real reason.
    client_run "RAID not enabled" 2 "rd.md=1"
    report_lacks '^md[0-9]+ : '
    report_has 'neither rd\.auto nor rd\.md\.uuid= is set'
    report_lacks 'rd\.md=0: removing'
    client_test_end
}

test_setup() {
    call_dracut \
        --add-confdir test-makeroot \
        -a "mdraid" \
        -i ./create-raid.sh /usr/lib/dracut/hooks/initqueue/01-create-raid.sh \
        -f "$TESTDIR"/initramfs.makeroot

    # Create the blank files to use as RAID members
    declare -a disk_args=()
    qemu_add_drive disk_args "$TESTDIR"/marker.img marker 1
    qemu_add_drive disk_args "$TESTDIR"/disk-1.img disk1 1
    qemu_add_drive disk_args "$TESTDIR"/disk-2.img disk2 1

    "$testdir"/run-qemu -nic none \
        "${disk_args[@]}" \
        -append "root=/dev/fakeroot quiet" \
        -initrd "$TESTDIR"/initramfs.makeroot
    test_marker_check dracut-raid-created

    # dracut writes the netroot= argument, including its password, into
    # initqueue hooks. Do the same here, without the need for a network.
    local hookdir="$TESTDIR"/overlay/var/lib/dracut/hooks/initqueue
    mkdir -p "$hookdir"/settled "$hookdir"/finished "$TESTDIR"/overlay/etc/udev/rules.d
    echo ": /sbin/iscsiroot dummy 'iscsi:user:secret-6:inuser:secret-7@192.0.2.1::::iqn' '/sysroot'" \
        > "$hookdir"/settled/test-password.sh
    echo "[ -f '/tmp/iscsistarted-iscsi:user:secret-8@192.0.2.1::::iqn' ]" \
        > "$hookdir"/finished/test-password.sh
    echo "# cifs://user:secret-9@192.0.2.1/share" \
        > "$TESTDIR"/overlay/etc/udev/rules.d/99-test-password.rules

    # test-makeroot provides dd, sync and poweroff for save-report.sh
    test_dracut \
        -a "mdraid test-makeroot" \
        -i ./save-report.sh /usr/lib/dracut/hooks/emergency/99-save-report.sh
}

# shellcheck disable=SC1090
. "$testdir"/test-functions
