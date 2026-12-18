#!/bin/bash

# called by dracut
depends() {
    local deps
    deps="udev-rules"

    if [[ -n ${user_devs[*]} ]] || _wait_for_host_devs; then
        deps+=" initqueue"
    fi

    echo "$deps"
    return 0
}

# Wait for the host devices (e.g. /usr, /boot or x-initrd.mount entries in
# fstab) only if host specific kernel command line options are stored.
# The devices explicitly requested with --add-device, --mount or add_device=
# (user_devs) are always waited for.
_wait_for_host_devs() {
    [[ $hostonly_cmdline == "yes" ]] && [[ -n ${host_devs[*]} ]]
}

# this dracut module needs to be ordered after the systemd-sysusers dracut module, so make sure
# that the root password set in for the emergency console in host-only mode

# called by dracut
install() {
    inst_multiple \
        cp \
        dmesg \
        flock \
        ln \
        ls \
        mkdir \
        mkfifo \
        mknod \
        modprobe \
        mount \
        mv \
        readlink \
        rm \
        rmmod \
        sed \
        setsid \
        sleep \
        tr \
        umount

    inst_multiple -o \
        chown \
        findmnt \
        kmod \
        less \
        halt \
        poweroff \
        reboot \
        sysctl

    inst_binary "${dracutbasedir}/dracut-util" "/usr/bin/dracut-util"

    ln -s dracut-util "${initdir}/usr/bin/dracut-getarg"
    ln -s dracut-util "${initdir}/usr/bin/dracut-getargs"

    # fallback when shell-interpreter is not included
    [ ! -e "${initdir}/bin/sh" ] && inst "/bin/sh"

    # add common users in /etc/passwd, it will be used by nfs/ssh currently
    # use password for hostonly images to facilitate secure sulogin in emergency console
    [[ $hostonly ]] && pwshadow='x'
    grep -qs '^root:' "$initdir/etc/passwd" || echo "root:$pwshadow:0:0::/root:/bin/sh" >> "$initdir/etc/passwd"

    if [[ $hostonly ]]; then
        # check if other dracut modules already created an entry for root in /etc/shadow
        if grep -qs '^root:' "$initdir/etc/shadow"; then
            grep -v '^root:' "$initdir/etc/shadow" > "$initdir/etc/shadow-"
            mv "$initdir/etc/shadow-" "$initdir/etc/shadow"
        fi
        # replace root password in the existing entry in etc/shadow
        # root password from host takes precedence over root password set by systemd-sysuser in hostonly mode
        # create a new entry for root in /etc/shadow
        grep '^root:' "${dracutsysrootdir-}"/etc/shadow >> "$initdir/etc/shadow"
    fi

    # install our scripts and hooks
    inst_script "$moddir/loginit.sh" "/sbin/loginit"
    inst_script "$moddir/rdsosreport.sh" "/sbin/rdsosreport"

    [ -e "${initdir}/lib" ] || mkdir -m 0755 -p "${initdir}"/lib
    mkdir -m 0755 -p "${initdir}"/lib/dracut
    mkdir -m 0755 -p "${initdir}"/var/lib/dracut/hooks

    mkdir -p "${initdir}"/tmp

    inst_simple "$moddir/dracut-lib.sh" "/lib/dracut-lib.sh"
    inst_simple "$moddir/dracut-dev-lib.sh" "/lib/dracut-dev-lib.sh"
    mkdir -p "${initdir}"/var

    [[ -d /lib/modprobe.d ]] && inst_multiple -o "/lib/modprobe.d/*.conf"
    [[ -d /usr/lib/modprobe.d ]] && inst_multiple -o "/usr/lib/modprobe.d/*.conf"
    [[ $hostonly ]] && inst_multiple -H -o /etc/modprobe.d/*.conf /etc/modprobe.conf

    inst_simple "$moddir/insmodpost.sh" /sbin/insmodpost.sh

    if ! dracut_module_included "systemd"; then
        inst_multiple switch_root || dfatal "Failed to install switch_root"
        # used by init.sh to apply /usr/lib/clock-epoch
        inst_multiple -o date
        inst_script "$moddir/init.sh" "/init"
        inst_hook cmdline 01 "$moddir/parse-kernel.sh"
        inst_hook cmdline 10 "$moddir/parse-root-opts.sh"

        {
            echo "NAME=dracut"
            echo "ID=dracut"
            echo "VERSION_ID=\"$DRACUT_VERSION\""
            echo 'ANSI_COLOR="0;34"'
        } > "${initdir}"/usr/lib/initrd-release
    fi

    ln -fs /proc/self/mounts "$initdir/etc/mtab"
    if [[ $ro_mnt == yes ]]; then
        echo ro >> "${initdir}/etc/cmdline.d/20-base.conf"
    fi

    echo "dracut-$DRACUT_VERSION" > "$initdir/lib/dracut/dracut-$DRACUT_VERSION"

    # The modification time of /usr/lib/clock-epoch is the earliest time the
    # system clock is set to during boot. systemd reads it natively, init.sh
    # reads it for non-systemd initrds. Use the initrd creation time (or
    # SOURCE_DATE_EPOCH for reproducible builds) to avoid booting with a clock
    # that is older than the initrd on systems without a working RTC.
    mkdir -p "${initdir}/usr/lib"
    touch "${initdir}/usr/lib/clock-epoch"

    ## wait for the devices which we need to bring up
    if [[ -n ${user_devs[*]} ]] || _wait_for_host_devs; then
        dracut_need_initqueue
        (
            if dracut_module_included "systemd"; then
                export DRACUT_SYSTEMD=1
            fi
            export PREFIX="$initdir"
            export hookdir=/var/lib/dracut/hooks

            # shellcheck source=dracut-dev-lib.sh
            . "$moddir/dracut-dev-lib.sh"

            if _wait_for_host_devs; then
                for _dev in "${host_devs[@]}"; do
                    for _dev2 in "${root_devs[@]}"; do
                        [[ $_dev == "$_dev2" ]] && continue 2
                    done

                    # We only actually wait for real devs - swap is only needed
                    # for resume and udev rules generated when parsing resume=
                    # argument take care of the waiting for us
                    for _dev2 in "${swap_devs[@]}"; do
                        [[ $_dev == "$_dev2" ]] && continue 2
                    done

                    _pdev=$(get_persistent_dev "$_dev")

                    case "$_pdev" in
                        /dev/?*) wait_for_dev "$_pdev" "infinity" ;;
                        *) ;;
                    esac
                done
            fi

            # The user explicitly asked for these devices, so wait for them
            # regardless of hostonly_cmdline.
            for _dev in "${user_devs[@]}"; do

                case "$_dev" in
                    /dev/?*) wait_for_dev "$_dev" "infinity" ;;
                    *) ;;
                esac

                _pdev=$(get_persistent_dev "$_dev")
                [[ $_dev == "$_pdev" ]] && continue

                case "$_pdev" in
                    /dev/?*) wait_for_dev "$_pdev" "infinity" ;;
                    *) ;;
                esac
            done
        )
    fi
}
