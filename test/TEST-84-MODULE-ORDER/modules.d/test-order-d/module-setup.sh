#!/bin/bash
# This file is part of dracut.
# SPDX-License-Identifier: GPL-2.0-or-later

check() {
    return 255
}

cmdline() {
    printf " d"
}

config() {
    echo "test-order-d" >> "$TESTDIR/config-order"
}

install() {
    echo "test-order-d" >> "$TESTDIR/install-order"
}
