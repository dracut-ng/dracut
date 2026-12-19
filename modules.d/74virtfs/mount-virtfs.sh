#!/bin/sh

command -v getarg > /dev/null || . /lib/dracut-lib.sh

filter_rootopts() {
    rootopts=$1
    # strip ro and rw options
    local OLDIFS="$IFS"
    IFS=,
    # shellcheck disable=SC2086
    set -- $rootopts
    IFS="$OLDIFS"
    local v
    while [ $# -gt 0 ]; do
        case $1 in
            rw | ro) ;;
            defaults) ;;
            *)
                v="$v,${1}"
                ;;
        esac
        shift
    done
    rootopts=${v#,}
    echo "$rootopts"
}

mount_root() {
    rootfs="9p"
    # rflags holds rootflags= plus ro/rw from the kernel command line;
    # append it so that it overrides the defaults
    _virtfs_flags="trans=virtio,version=9p2000.L${rflags:+,${rflags}}"

    modprobe 9pnet_virtio

    mount -t ${rootfs} -o "$_virtfs_flags",ro "${root#virtfs:}" "$NEWROOT"

    rootopts=
    if getargbool 1 rd.fstab \
        && ! getarg rootflags \
        && [ -f "$NEWROOT/etc/fstab" ] \
        && ! [ -L "$NEWROOT/etc/fstab" ]; then
        # if $NEWROOT/etc/fstab contains special mount options for
        # the root filesystem,
        # remount it with the proper options
        rootopts="defaults"
        while read -r dev mp _ opts rest || [ -n "$dev" ]; do
            # skip comments
            [ "${dev%%#*}" != "$dev" ] && continue

            if [ "$mp" = "/" ]; then
                rootopts=$opts
                break
            fi
        done < "$NEWROOT/etc/fstab"

        rootopts=$(filter_rootopts "$rootopts")
    fi

    # we want the command line flags to take precedence so prepend rootopts
    # to them; _virtfs_flags is guaranteed to not be empty
    _virtfs_flags="${rootopts:+${rootopts},}${_virtfs_flags}"

    umount "$NEWROOT"

    info "Remounting ${root#virtfs:} with -o ${_virtfs_flags}"
    mount -t ${rootfs} -o "$_virtfs_flags" "${root#virtfs:}" "$NEWROOT" 2>&1 | vinfo

}

if [ "${fstype}" = "9p" ] || [ "${root%%:*}" = "virtfs" ]; then
    mount_root
fi
:
