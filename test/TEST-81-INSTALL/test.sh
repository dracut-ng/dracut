#!/usr/bin/env bash
# This file is part of dracut.
# SPDX-License-Identifier: GPL-2.0-or-later
set -eu

# Uncomment this to debug failures
#DEBUG="1"

# shellcheck disable=SC2034
TEST_DESCRIPTION="test dracut-install"

test_check() {
    require_binaries_for_test dracut-install
}

test_setup() {
    mkdir -p "$TESTDIR/target/usr/bin" "$TESTDIR/host/bin"
}

test_run() {
    local target="$TESTDIR/target"
    local name="binary-target-only"
    local missing="binary-missing"
    local hostname="binary-host-only"
    local output

    echo "I: Testing binary existing in target PATH is accepted"
    : > "$target/usr/bin/$name"
    DRACUT_INSTALL_PATH=/usr/bin:/bin dracut-install ${DEBUG:+--debug} -D "$target" -a "$name"

    echo "I: Testing symlink existing in target PATH is accepted"
    ln -s "$name" "$target/usr/bin/$name-link"
    DRACUT_INSTALL_PATH=/usr/bin:/bin dracut-install ${DEBUG:+--debug} -D "$target" -a "$name-link"

    echo "I: Testing explicit destination existing in target is accepted"
    DRACUT_INSTALL_PATH=/usr/bin:/bin dracut-install ${DEBUG:+--debug} -D "$target" "$hostname" "/usr/bin/$name"

    echo "I: Testing missing binary in target still fails"
    output="$TESTDIR/$missing.log"
    if DRACUT_INSTALL_PATH=/usr/bin:/bin dracut-install ${DEBUG:+--debug} -D "$target" -a "$missing" > "$output" 2>&1; then
        echo >&2 "E: dracut-install accepted missing binary '$missing'"
        return 1
    fi
    grep -q "ERROR: installing '$missing'" "$output"

    echo "I: Testing binary from host is still installed"
    printf '#!/bin/sh\nexit 0\n' > "$TESTDIR/host/bin/$hostname"
    chmod +x "$TESTDIR/host/bin/$hostname"
    mkdir "$TESTDIR/host-target"
    # Like dracut.sh, disable xattr copying: busybox cp lacks --preserve=xattr
    DRACUT_NO_XATTR=1 DRACUT_INSTALL_PATH="$TESTDIR/host/bin" dracut-install ${DEBUG:+--debug} -D "$TESTDIR/host-target" -a "$hostname"
    [[ -f "$TESTDIR/host-target$TESTDIR/host/bin/$hostname" ]]
}

# shellcheck disable=SC1090
. "$testdir"/test-functions
