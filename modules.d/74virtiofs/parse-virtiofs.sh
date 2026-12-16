#!/bin/sh
# Accepted formats:
# 	rootfstype=virtiofs root=<tag>
# 	root=virtiofs:<tag>

if [ "${fstype}" = "virtiofs" ] || [ "${root%%:*}" = "virtiofs" ]; then
    # shellcheck disable=SC2034
    rootok=1

    # Since Linux 6.9 the tags of discovered virtiofs devices are listed in
    # /sys/fs/virtiofs/<N>/tag. The virtio device may be probed after udev
    # has settled, so wait for the root tag before trying to mount it.
    load_fstype virtiofs > /dev/null 2>&1
    if [ -d /sys/fs/virtiofs ]; then
        _tag=$(str_replace "${root#virtiofs:}" "'" "'\\''")
        printf '%s\n' "for _t in /sys/fs/virtiofs/*/tag; do [ -e \"\$_t\" ] && read -r _tag < \"\$_t\" && [ \"\$_tag\" = '$_tag' ] && exit 0; done; exit 1" \
            > "$hookdir"/initqueue/finished/virtiofs-root.sh
        unset _tag
    fi
fi
