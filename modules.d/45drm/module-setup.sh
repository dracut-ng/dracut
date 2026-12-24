#!/bin/bash

# called by dracut
check() {
    return 255
}

# Print the kernel modules that the modprobe configuration blacklists or
# disables ("install <module> /bin/false"), or that the kernel command line
# for new kernels blacklists, and that are not loaded.
# udev does not autoload them, so the KMS driver scan below must skip them.
blacklisted_unloaded_modules() {
    local dir conf mod arg
    local -a args=() mods=()
    local -A seen=()

    {
        # a file in /etc overrides a file with the same name in /run or /usr/lib
        for dir in /etc /run /usr/lib /lib; do
            for conf in "${dracutsysrootdir-}$dir"/modprobe.d/*.conf; do
                [[ -f $conf ]] || continue
                [[ ${seen[${conf##*/}]-} ]] && continue
                seen[${conf##*/}]=1
                sed -n -E \
                    -e 's/^[[:space:]]*blacklist[[:space:]]+([^[:space:]]+).*/\1/p' \
                    -e 's/^[[:space:]]*install[[:space:]]+([^[:space:]]+)[[:space:]]+(\/usr)?\/bin\/(false|true)([[:space:]].*)?$/\1/p' \
                    "$conf"
            done
        done

        # The kernel command line that kernel-install and grubby use for new
        # kernels, like the one in 50-dracut.install. /proc/cmdline is not
        # used: it describes the current boot, e.g. an installer booted with
        # modprobe.blacklist=nouveau, and not the boot of the new initramfs.
        for conf in /etc/kernel/cmdline /usr/lib/kernel/cmdline; do
            [[ -f ${dracutsysrootdir-}$conf ]] || continue
            read -r -d '' -a args < "${dracutsysrootdir-}$conf" || :
            break
        done
        for arg in "${args[@]}"; do
            case $arg in
                modprobe.blacklist=* | module_blacklist=* | rd.driver.blacklist=*)
                    IFS=, read -r -a mods <<< "${arg#*=}"
                    printf '%s\n' "${mods[@]}"
                    ;;
            esac
        done
    } | while read -r mod; do
        mod=${mod//-/_}
        [[ -e /sys/module/$mod ]] || echo "$mod"
    done
}

# called by dracut
installkernel() {
    # Include KMS capable drm drivers

    if [[ ${DRACUT_ARCH} == arm* || ${DRACUT_ARCH} == aarch64 || ${DRACUT_ARCH} == riscv* ]]; then
        # arm/aarch64/riscv specific modules needed by drm
        hostonly=$(optional_hostonly) instmods \
            leds-qcom-lpg \
            "=drivers/gpu/drm/i2c" \
            "=drivers/gpu/drm/panel" \
            "=drivers/gpu/drm/bridge" \
            "=drivers/video/backlight"
    fi

    # SpacemiT K3: the DP PHY is only reachable from the bridge through a
    # devicetree phandle, which none of the selection rules above follows
    if [[ ${DRACUT_ARCH} == riscv* ]]; then
        hostonly=$(optional_hostonly) instmods phy-k3-inno-dp
    fi

    hostonly=$(optional_hostonly) instmods amdkfd hyperv_fb "=drivers/pwm"

    # if the hardware is present, include module even if it is not currently loaded,
    # as we could e.g. be in the installer; nokmsboot boot parameter will disable
    # loading of the driver if needed. Skip drivers that are blacklisted and
    # not loaded: they would never be loaded for the hardware (for example
    # nouveau with the proprietary NVIDIA driver) and can pull in a lot of
    # firmware.
    if [[ $hostonly ]]; then
        local -a _mods
        local i modlink modname _omit=$omit_drivers

        for i in /sys/bus/{pci/devices,platform/devices,virtio/devices,soc/devices/soc?,vmbus/devices}/*/modalias; do
            [[ -e $i ]] || continue
            [[ -n $(< "$i") ]] || continue
            mapfile -t -O "${#_mods[@]}" _mods < "$i"
        done
        if ((${#_mods[@]})); then
            for modname in $(blacklisted_unloaded_modules); do
                _omit+="${_omit:+|}^${modname}\$"
            done
            if omit_drivers=$_omit hostonly="" dracut_instmods --silent -o -s "drm_crtc_init|drm_dev_register|drm_encoder_init" -S "iw_handler_get_spy" "${_mods[@]}"; then
                if strstr "$(modinfo -F filename "${_mods[@]}" 2> /dev/null)" radeon.ko; then
                    hostonly='' instmods amdkfd
                fi
            fi
        fi
        # if there is a privacy screen then its driver must be loaded before the
        # kms driver will bind, otherwise its probe() will return -EPROBE_DEFER
        # note privacy screens always register, even with e.g. nokmsboot
        for i in /sys/class/drm/privacy_screen-*/device/driver/module; do
            [[ -L $i ]] || continue
            modlink=$(readlink "$i")
            modname="${modlink##*/}"
            hostonly=$(optional_hostonly) instmods "$modname"
        done
    else
        dracut_instmods -o -s "drm_crtc_init|drm_dev_register|drm_encoder_init" "=drivers/gpu/drm" "=drivers/staging"
        # also include privacy screen providers (see above comment)
        # atm all providers live under drivers/platform/x86
        dracut_instmods -o -s "drm_privacy_screen_register" "=drivers/platform/x86"
    fi
}
