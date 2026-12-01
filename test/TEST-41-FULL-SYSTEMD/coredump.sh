#!/bin/sh
# Create a coredump inside the initramfs (before switch_root) to verify that
# the content of /var/lib/systemd is preserved in /run/initramfs/systemd.

# shellcheck disable=SC3045  # ulimit -c is supported by dash and busybox
ulimit -c unlimited

sleep 600 &
kill -SEGV $!

# wait for systemd-coredump to store the coredump
_i=0
while [ "$_i" -lt 60 ]; do
    for _f in /var/lib/systemd/coredump/core.*; do
        [ -e "$_f" ] && break 2
    done
    sleep 1
    _i=$((_i + 1))
done
unset _i _f
