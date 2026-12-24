#!/bin/sh
set -eu

# required binaries: cat grep

# verify that systemd.volatile=overlay is applied to the root filesystem
read -r cmdline < /proc/cmdline
case " $cmdline " in
    *" systemd.volatile=overlay "*)
        if ! grep -q '^overlay / overlay ' /proc/mounts; then
            echo "Error: systemd.volatile=overlay requested, but / is not an overlay mount." >> /run/failed
        fi
        ;;
esac

# Dump /proc/mounts at the end if there were any failures for easier debugging
if [ -s /run/failed ]; then
    {
        echo ">>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>> /proc/mounts >>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>"
        cat /proc/mounts
        echo "<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<< /proc/mounts <<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<"
    } >> /run/failed
fi
