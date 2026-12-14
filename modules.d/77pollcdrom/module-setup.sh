#!/bin/bash

# This module is deprecated and does nothing. It used to re-trigger CD-ROM
# devices on kernels without in-kernel disk event polling (before 2.6.38).
# It is kept so that callers passing "--add pollcdrom" do not fail.
# TODO: remove this module in a future release.

# called by dracut
check() {
    return 255
}

# called by dracut
install() {
    dwarn "dracut module 'pollcdrom' is deprecated and does nothing, it will be removed in a future release."
}
