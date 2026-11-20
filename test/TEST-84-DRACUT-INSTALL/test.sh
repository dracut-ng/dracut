#!/usr/bin/env bash
# CI variants: omitsystemd
# This file is part of dracut.
# SPDX-License-Identifier: GPL-2.0-or-later
set -eu

# shellcheck disable=SC2034
TEST_DESCRIPTION="dracut-install preserves SUID/SGID when copying files"

test_check() {
    require_binaries_for_test cc dracut-install
}

test_setup() {
    mkdir -p "$TESTDIR/src" "$TESTDIR/dest"

    cc -shared -fPIC -O2 -Wall -Wextra \
        -o "$TESTDIR/clone-ioctl-stub.so" \
        "$(dirname "$0")/clone-ioctl-stub.c"

    # Non-empty so clone vs cp paths are distinguishable by destination size:
    # stubbed clone leaves the file empty; cp copies the bytes.
    printf '#!/bin/sh\necho setid-test\n' > "$TESTDIR/src/setidtest"
    chmod 6755 "$TESTDIR/src/setidtest"
}

install_and_check() {
    local clone_mode="$1"
    local expected_size="$2"
    local dest="$TESTDIR/dest/bin/setidtest"
    local mode size

    rm -f "$dest"
    mkdir -p "${dest%/*}"

    LD_PRELOAD="$TESTDIR/clone-ioctl-stub.so" \
        DRACUT_TEST_CLONE="$clone_mode" \
        DRACUT_NO_XATTR=1 \
        dracut-install -D "$TESTDIR/dest" "$TESTDIR/src/setidtest" /bin/setidtest

    if [[ ! -e $dest ]]; then
        echo "destination file was not installed: $dest"
        return 1
    fi

    size=$(stat -c '%s' "$dest")
    if [[ $size -ne $expected_size ]]; then
        echo "DRACUT_TEST_CLONE=$clone_mode: expected size $expected_size, got $size"
        return 1
    fi

    mode=$(stat -c '%a' "$dest")
    if [[ $mode != 6755 ]]; then
        echo "DRACUT_TEST_CLONE=$clone_mode: SUID/SGID not preserved: expected 6755, got $mode"
        return 1
    fi
}

test_run() {
    local src_size

    src_size=$(stat -c '%s' "$TESTDIR/src/setidtest")

    # Clone success path: empty dest (stub does not copy data).
    install_and_check 1 0

    # Clone failure path: cp fallback copies the file contents.
    install_and_check 0 "$src_size"
}

# shellcheck disable=SC1090
. "$testdir"/test-functions
