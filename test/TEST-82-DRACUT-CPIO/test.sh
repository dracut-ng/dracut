#!/usr/bin/env bash
# CI variants: hostonlystrict omitsystemd
# This file is part of dracut.
# SPDX-License-Identifier: GPL-2.0-or-later
set -eu

# shellcheck disable=SC2034
TEST_DESCRIPTION="kernel cpio extraction tests for dracut-cpio"
# see dracut-cpio source for unit tests

test_check() {
    require_binaries_for_test dracut-cpio
}

test_dracut_cpio() {
    local tdir="$TESTDIR/cpio-test/$1"
    shift
    # --enhanced-cpio tells dracut to use dracut-cpio instead of GNU cpio
    local dracut_cpio_params=("--enhanced-cpio" "$@")
    local -a install_poweroff=()
    echo "SUBTEST: ${dracut_cpio_params[*]}"

    mkdir -p "$tdir"

    # poweroff is shipped in a separate package on some distributions (e.g.
    # systemd-sysvcompat on Arch Linux). The shutdown module provides it then.
    if command -v poweroff > /dev/null; then
        install_poweroff=(--install poweroff)
    fi

    cat > "$tdir/init.sh" << EOF
echo "Image with ${dracut_cpio_params[*]} booted successfully"
poweroff -f
EOF

    test_dracut \
        --no-kernel --drivers "" \
        --add-confdir "$TESTDIR/confdir-a" \
        --add-confdir "$TESTDIR/confdir-b" \
        "${dracut_cpio_params[@]}" \
        --include "$tdir/init.sh" /usr/lib/dracut/hooks/emergency/00-init.sh \
        "${install_poweroff[@]}" \
        --install "$TESTDIR/items/cmdline\\ file"

    check_install_items

    "$testdir"/run-qemu \
        -daemonize -pidfile "$tdir/vm.pid" \
        -serial "file:$tdir/console.out" \
        -append "panic=1 oops=panic softlockup_panic=1 rd.shell=1 quiet" \
        -initrd "$TESTDIR"/initramfs.testing

    timeout=120
    while [[ -f $tdir/vm.pid ]] \
        && kill -0 "$(head -n1 "$tdir/vm.pid")" 2> /dev/null; do
        echo "$timeout - awaiting VM shutdown"
        sleep 1
        [[ $((timeout--)) -gt 0 ]]
    done

    cat "$tdir/console.out"
    grep -q "Image with ${dracut_cpio_params[*]} booted successfully" \
        "$tdir/console.out"
    rm "$TESTDIR"/initramfs.testing
}

test_run() {
    if [[ ${V-} -ge 1 ]]; then
        echo "found dracut-cpio: $(command -v dracut-cpio)"
    fi
    # dracut-cpio is typically used with compression and strip disabled, to
    # increase the chance of (reflink) extent sharing.
    test_dracut_cpio "simple" "--no-compress" "--nostrip"
    # dracut-cpio should still work fine with compression and stripping enabled
    test_dracut_cpio "compress" "--gzip" "--nostrip"
    test_dracut_cpio "strip" "--gzip" "--strip"
}

# Files with spaces in their names must be installed when the spaces are
# escaped, from the configuration and from the command line. Wildcards in
# the lists must still work.
check_install_items() {
    local listing f ret=0
    listing=$(lsinitrd "$TESTDIR"/initramfs.testing)
    for f in "conf file" "cmdline file" "optional file" "glob-match" "confdir-a" "confdir-b"; do
        if ! grep -qF -- "${TESTDIR#/}/items/$f" <<< "$listing"; then
            echo "Error: '$TESTDIR/items/$f' should have been included in the initramfs" >&2
            ret=1
        fi
    done
    return "$ret"
}

test_setup() {
    mkdir -p "$TESTDIR"/cpio-test "$TESTDIR"/items "$TESTDIR"/dracut.conf.d \
        "$TESTDIR"/confdir-a "$TESTDIR"/confdir-b
    touch "$TESTDIR/items/conf file" "$TESTDIR/items/cmdline file" \
        "$TESTDIR/items/optional file" "$TESTDIR/items/glob-match" \
        "$TESTDIR/items/confdir-a" "$TESTDIR/items/confdir-b"
    # --add-confdir can be specified multiple times
    echo "install_items+=\" $TESTDIR/items/confdir-a \"" > "$TESTDIR"/confdir-a/a.conf
    echo "install_items+=\" $TESTDIR/items/confdir-b \"" > "$TESTDIR"/confdir-b/b.conf
    cat > "$TESTDIR"/dracut.conf.d/install-items.conf << EOF
install_items+=" $TESTDIR/items/conf\\ file $TESTDIR/items/glob-* "
install_optional_items+=" $TESTDIR/items/optional\\ file $TESTDIR/items/missing\\ file "
EOF
}

# shellcheck disable=SC1090
. "$testdir"/test-functions
