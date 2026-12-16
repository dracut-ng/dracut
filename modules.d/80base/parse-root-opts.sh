#!/bin/sh

# shellcheck disable=SC2034
root=$(getarg root=)

rflags="$(getarg rootflags=)"
# like the kernel and systemd, the last of "ro" and "rw" wins and it takes
# precedence over "ro" or "rw" in rootflags=
_rootrw="$(getrootrw)"
[ -n "$_rootrw" ] && rflags="${rflags:+${rflags},}${_rootrw}"
unset _rootrw

fstype="$(getarg rootfstype=)"
if [ -z "$fstype" ]; then
    fstype="auto"
fi
