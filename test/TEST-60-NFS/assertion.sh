#!/bin/sh

# required binaries: cat grep

. /lib/dracut-lib.sh
. /lib/url-lib.sh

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
