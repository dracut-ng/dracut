#!/bin/bash
# This file is part of dracut.
# SPDX-License-Identifier: GPL-2.0-or-later

check() {
    return 255
}

cmdline() {
    printf " a"
}

config() {
    echo "test-order-a" >> "$TESTDIR/config-order"
}

install() {
    echo "test-order-a" >> "$TESTDIR/install-order"
}
