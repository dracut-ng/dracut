#!/bin/bash
# This file is part of dracut.
# SPDX-License-Identifier: GPL-2.0-or-later

check() {
    return 255
}

cmdline() {
    printf " c"
}

config() {
    echo "test-order-c" >> "$TESTDIR/config-order"
}

install() {
    echo "test-order-c" >> "$TESTDIR/install-order"
}
