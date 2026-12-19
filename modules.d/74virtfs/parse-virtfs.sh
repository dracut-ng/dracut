#!/bin/sh
# Accepted formats:
# 	rootfstype=9p root=<tag>
# 	root=virtfs:<tag>

if [ "${fstype}" = "9p" ] || [ "${root%%:*}" = "virtfs" ]; then
    modprobe 9pnet_virtio

    # shellcheck disable=SC2034
    rootok=1
fi
