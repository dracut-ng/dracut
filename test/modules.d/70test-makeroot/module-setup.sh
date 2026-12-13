#!/bin/bash

check() {
    # Only include the module if another module requires it
    return 255
}

depends() {
    echo "rootfs-block kernel-modules qemu initqueue"
}

# poweroff is shipped in a separate package on some distributions (e.g.
# systemd-sysvcompat on Arch Linux). The create-root scripts only call
# "poweroff -f", which systemctl handles without contacting PID 1.
install_poweroff() {
    local _systemctl

    if find_binary poweroff > /dev/null; then
        inst_multiple poweroff
    elif _systemctl=$(find_binary systemctl); then
        inst_multiple systemctl
        ln_r "$_systemctl" /usr/sbin/poweroff
    else
        dfatal "Could not find poweroff or systemctl to provide it"
        return 1
    fi
}

install() {
    inst_multiple cp dd umount sync mkfs.ext4
    install_poweroff || return 1
    inst_hook initqueue/finished 01 "$moddir/finished-false.sh"
}
