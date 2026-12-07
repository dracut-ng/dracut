#!/bin/sh
set -eu

# required binaries: grep

# the root filesystem must be mounted from the dm-verity device
grep -q '^/dev/mapper/root / ' /proc/self/mounts
