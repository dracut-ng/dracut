#!/bin/bash
# This file is part of dracut.
# SPDX-License-Identifier: GPL-2.0-or-later

# Prerequisite check(s) for module.
check() {
    # If the binary(s) requirements are not fulfilled the module can't be installed.
    require_binaries systemd-cryptenroll || return 1
    [[ -e "${dracutsysrootdir-}$systemdsystemunitdir"/systemd-cryptenroll-firstboot.service ]] || return 1

    # Return 255 to only include the module, if another module requires it.
    return 255
}

# Module dependency requirements.
depends() {
    # systemd-cryptenroll enrolls credentials into LUKS volumes,
    # so the same token support as for unlocking them is needed.
    echo systemd-cryptsetup
    return 0
}

# Config adjustments before installing anything.
config() {
    add_dlopen_features+=" libsystemd-shared-*.so:cryptsetup,libcrypto "
}

# Install the required file(s) for the module in the initramfs.
install() {
    inst_multiple \
        "$systemdsystemunitdir"/systemd-cryptenroll-firstboot.service \
        "$systemdsystemunitdir"/initrd.target.wants/systemd-cryptenroll-firstboot.service \
        systemd-cryptenroll

    inst_multiple -o \
        "$systemdsystemunitdir/systemd-cryptenroll-firstboot.service.d/*.conf"

    # Install the hosts local user configurations if enabled.
    if [[ $hostonly ]]; then
        inst_multiple -H -o \
            "$systemdsystemconfdir"/systemd-cryptenroll-firstboot.service \
            "$systemdsystemconfdir/systemd-cryptenroll-firstboot.service.d/*.conf"
    fi
}
