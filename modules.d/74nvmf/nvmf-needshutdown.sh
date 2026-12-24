#!/bin/sh
# Nothing in the real root disconnects the pre-OS controllers:
# nvmf-shutdown.sh does, after the root is unmounted.

command -v need_shutdown > /dev/null || . /lib/dracut-lib.sh

for o in /run/nvme/registry/nvme*/owner; do
    [ -f "$o" ] || continue
    # nvme-cli leaves the entry of a removed controller in place
    n=${o%/owner}
    [ -d "/sys/class/nvme/${n##*/}" ] || continue
    case "$(cat "$o")" in
        pre-os | nbft)
            need_shutdown
            break
            ;;
    esac
done
