#!/bin/sh

export PATH=/usr/sbin:/usr/bin:/sbin:/bin

# switch_root from busybox does not move /proc, /sys and /dev to the new root.
# The root file system is read-only, so do not create the mount points.
[ -e /proc/self/mounts ] || mount -t proc -o nosuid,noexec,nodev proc /proc
grep -q '^sysfs /sys sysfs' /proc/self/mounts \
    || mount -t sysfs -o nosuid,noexec,nodev sysfs /sys
grep -q '^devtmpfs /dev devtmpfs' /proc/self/mounts \
    || mount -t devtmpfs -o mode=755,noexec,nosuid,strictatime devtmpfs /dev

: > /dev/watchdog
. /lib/dracut-lib.sh
. /lib/url-lib.sh

# shellcheck disable=SC2317,SC2329  # called via EXIT trap
_poweroff() {
    local exit_code="$?"

    [ "$exit_code" -eq 0 ] || echo "Error: $0 failed with exit code $exit_code."
    echo "Powering down."

    if [ -d /usr/lib/systemd/system ]; then
        # graceful poweroff
        systemctl start poweroff.target --job-mode=replace-irreversibly --no-block
    else
        # force immediate poweroff
        poweroff -f
    fi
}

trap _poweroff EXIT
exec > /dev/console 2>&1

echo "made it to the NFS client rootfs!"

report_result() {
    if [ -s /run/failed ]; then
        echo "**************************FAILED**************************"
        cat /run/failed
        echo "**************************FAILED**************************"
    else
        # writing a marker is not necessary for all tests, but only for those that
        # verify it using test_marker_check()
        if [ -e /dev/disk/by-id ]; then
            echo "dracut-root-block-success" | dd oflag=direct status=none of=/dev/disk/by-id/scsi-0QEMU_QEMU_HARDDISK_marker
            sync /dev/disk/by-id/scsi-0QEMU_QEMU_HARDDISK_marker
        fi
        echo "All OK"
    fi
}

get_cmdline_value() {
    local tok
    read -r cmdline < /proc/cmdline
    for tok in $cmdline; do
        case "$tok" in
            "$1"=*)
                printf '%s\n' "${tok#"$1"=}"
                return 0
                ;;
        esac
    done
}

check_nfs_mount_dev() {
    local dev="$1"
    local expected_server="$2"

    if [ "${dev%%:*}" != "$expected_server" ]; then
        echo "wrong server: got: ${dev%%:*} expected: $expected_server" >> /run/failed
    fi
}

check_nfs_mount_opts() {
    local opts="$1"
    local expected_opts="$2"
    local expected found

    [ -n "$expected_opts" ] || return 0

    expected=1
    case "$expected_opts" in
        -*)
            expected=0
            expected_opts=${expected_opts#?}
            ;;
    esac

    case ",$opts," in
        *",$expected_opts,"*)
            found=1
            ;;
        *)
            found=0
            ;;
    esac

    if [ $found -ne $expected ]; then
        echo "got options: $opts" >> /run/failed
        if [ $expected -eq 0 ]; then
            echo "did not expect option: $expected_opts" >> /run/failed
        else
            echo "missing option: $expected_opts" >> /run/failed
        fi
    fi
}

test_fetching_file_from_nfs() {
    local dev="$1"
    local serverip="${dev%:*}"
    local path="${dev#*:}"
    echo serverip="${serverip}"
    echo path="${path}"
    echo /proc/mounts status
    cat /proc/mounts

    echo test:nfs_fetch_url nfs::"${serverip}":"${path}"/root/fetchfile
    if nfs_fetch_url nfs::"${serverip}":"${path}"/root/fetchfile /run/nfsfetch.out; then
        echo nfsfetch-OK
    else
        echo "NFS fetch failed" >> /run/failed
    fi
}

while read -r dev _ fstype opts rest || [ -n "$dev" ]; do
    [ "$fstype" != "nfs" ] && [ "$fstype" != "nfs4" ] && continue
    break
done < /proc/mounts
if [ "$fstype" != "nfs" ] && [ "$fstype" != "nfs4" ]; then
    echo "failed to find nfs or nfs4 mount" >> /run/failed
    report_result
    exit 0
fi

check_nfs_mount_dev "$dev" "$(get_cmdline_value test.server)"
check_nfs_mount_opts "$opts" "$(get_cmdline_value test.opts)"

# fail the test if rd.overlay did not work as expected
if grep -qF 'rd.overlay' /proc/cmdline; then
    if ! strstr "$(cat /proc/mounts)" LiveOS_rootfs; then
        echo "failed to find LiveOS_rootfs mount" >> /run/failed
    fi
fi

test_fetching_file_from_nfs "$dev"

: > /dev/watchdog

report_result
