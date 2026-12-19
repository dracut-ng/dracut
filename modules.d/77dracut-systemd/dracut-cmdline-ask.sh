#!/bin/sh

command -v getarg > /dev/null || . /lib/dracut-lib.sh

getarg "rd.cmdline=ask" || exit 0

sleep 0.5
printf '\n'
sleep 0.5
cat << 'EOF'
    ========================================================================
(o<                                                                          >o)
//\                           INPUT REQUIRED !!!                             /\\
V_/_                                                                        _\_V
    ========================================================================
EOF
sleep 0.5
printf '\n'
sleep 0.5
printf ' Enter additional parameters for the kernel command line or install program.\n'
sleep 0.5
printf ' End with a single "." or Ctrl+D on a blank line:\n'
sleep 0.5

# Ignore Ctrl+C (the D key is too close to C)
trap '' SIGINT

# In POSIX sh, read -p is undefined, but dash supports it
# shellcheck disable=SC3045
while read -r -p "> " ${BASH:+-e} line || [ -n "$line" ]; do
    [ "$line" = "." ] && break
    [ -n "$line" ] && printf -- "%s\n" "$line" >> /etc/cmdline.d/99-cmdline-ask.conf
done

# Restore Ctrl+C
trap - SIGINT

exit 0
