#!/bin/sh

if [ -e /etc/lvm/lvm.conf ] && ! getargbool 1 rd.lvm.conf; then
    rm -f -- /etc/lvm/lvm.conf
fi

LV_DEVS="$(getargs rd.lvm.vg) $(getargs rd.lvm.lv)"

if ! getargbool 1 rd.lvm \
    || { [ -z "$LV_DEVS" ] && ! getargbool 0 rd.auto; }; then
    info "rd.lvm=0: removing LVM activation"
    # /usr might be read-only, so mask the rules via /etc/udev/rules.d
    for f in /usr/lib/udev/rules.d/64-lvm*.rules /lib/udev/rules.d/64-lvm*.rules; do
        [ -f "$f" ] || continue
        ln -sf /dev/null "/etc/udev/rules.d/${f##*/}"
    done
else
    for dev in $LV_DEVS; do
        wait_for_dev -n "/dev/$dev"
    done
fi
