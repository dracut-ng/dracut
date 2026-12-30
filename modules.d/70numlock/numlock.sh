#!/bin/sh
i=1
# 6 is the default value of the NAutoVTs option of the systemd login manager
while [ "${i}" -le 6 ]; do
    setleds -D +num < /dev/tty"${i}"
    i=$((i + 1))
done

# The initqueue runs its hooks repeatedly, e.g. while waiting for a passphrase.
# Only run once, to not turn Num Lock on again after the user turned it off.
rm -f -- "$job"
