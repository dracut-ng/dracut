#!/bin/sh
# Disconnect the pre-OS controllers (owner pre-os, or nbft up to
# nvme-cli 3.2). stdin is the console: keep nvme from prompting.

_do_nvmf_shutdown() {
    local final="$1"
    local owner

    if strstr "$(cat /proc/mounts)" "/oldroot"; then
        [ -n "$final" ] && warn "nvmf: /oldroot is still mounted, not disconnecting the pre-OS controllers"
        return 1
    fi

    echo "nvmf: disconnecting the controllers of the pre-OS environment"
    for owner in pre-os nbft; do
        nvme disconnect-all --owner "$owner" < /dev/null
    done
    return 0
}

_do_nvmf_shutdown "$1"
