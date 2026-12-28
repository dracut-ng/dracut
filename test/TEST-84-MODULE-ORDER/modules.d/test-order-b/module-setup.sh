#!/bin/bash
# This file is part of dracut.
# SPDX-License-Identifier: GPL-2.0-or-later

check() {
    return 255
}

cmdline() {
    printf " b"
}

config() {
    echo "test-order-b" >> "$TESTDIR/config-order"
}

install() {
    echo "test-order-b" >> "$TESTDIR/install-order"
}
