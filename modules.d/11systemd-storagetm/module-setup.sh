#!/bin/bash
# This file is part of dracut.
# SPDX-License-Identifier: GPL-2.0-or-later

# Prerequisite check(s) for module.
check() {
    # If the binary(s) requirements are not fulfilled the module can't be installed.
    require_binaries "$systemdutildir"/systemd-storagetm || return 1

    # Return 255 to only include the module, if another module requires it.
    return 255
}

# Module dependency requirements.
depends() {
    # storage-target-mode.target pulls in systemd-networkd and
    # systemd-network-generator to configure the network.
    echo systemd systemd-networkd systemd-udevd systemd-journald
    return 0
}

# Install the required kernel module(s) for the module in the initramfs.
installkernel() {
    hostonly='' instmods configfs nvmet_tcp thunderbolt_net
}

# Install the required file(s) for the module in the initramfs.
install() {
    inst_multiple -o \
        "$systemdutildir"/systemd-storagetm \
        "$systemdsystemunitdir"/storage-target-mode.target \
        "$systemdsystemunitdir/storage-target-mode.target.d/*.conf" \
        "$systemdsystemunitdir"/systemd-storagetm.service \
        "$systemdsystemunitdir/systemd-storagetm.service.d/*.conf" \
        "$systemdsystemunitdir"/modprobe@.service

    # Measure entering storage target mode, if TPM PCR measurement is used.
    if dracut_module_included "systemd-pcrextend"; then
        inst_multiple -o \
            "$systemdsystemunitdir"/systemd-pcrphase-storage-target-mode.service \
            "$systemdsystemunitdir"/storage-target-mode.target.wants/systemd-pcrphase-storage-target-mode.service
    fi

    # Install the hosts local user configurations if enabled.
    if [[ $hostonly ]]; then
        inst_multiple -H -o \
            "$systemdsystemconfdir"/storage-target-mode.target \
            "$systemdsystemconfdir/storage-target-mode.target.d/*.conf" \
            "$systemdsystemconfdir"/systemd-storagetm.service \
            "$systemdsystemconfdir/systemd-storagetm.service.d/*.conf"
    fi
}
