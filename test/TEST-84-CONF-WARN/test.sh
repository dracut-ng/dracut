#!/usr/bin/env bash
# This file is part of dracut.
# SPDX-License-Identifier: GPL-2.0-or-later
set -eu

# shellcheck disable=SC2034
TEST_DESCRIPTION="warn about missing whitespace around double-quoted += values"

test_check() {
    require_binaries_for_test grep sed
}

# Load check_conf_file() from dracut.sh without running dracut so the test
# only exercises the configuration file check and does not build an image.
load_check_conf_file() {
    # shellcheck disable=SC1090
    eval "$(sed -n '/^check_conf_file()/,/^}/p' "$basedir"/dracut.sh)"
}

# assert_warns <config line>: the line must be reported
assert_warns() {
    printf '%s\n' "$1" > "$TESTDIR"/test.conf
    # Capture the output first: grep -q may exit before check_conf_file has
    # written all of its warnings, which would fail under pipefail with V=1.
    local out
    out=$(check_conf_file "$TESTDIR"/test.conf 2>&1)
    if ! grep -q "should have surrounding white spaces" <<< "$out"; then
        echo "E: expected a warning for: $1" >&2
        return 1
    fi
}

# assert_silent <config line>: the line must not be reported
assert_silent() {
    printf '%s\n' "$1" > "$TESTDIR"/test.conf
    local out
    out=$(check_conf_file "$TESTDIR"/test.conf 2>&1)
    if grep -q "should have surrounding white spaces" <<< "$out"; then
        echo "E: unexpected warning for: $1" >&2
        return 1
    fi
}

test_run() {
    load_check_conf_file

    # Missing whitespace is reported for either side.
    assert_warns 'kernel_cmdline+="foo"'
    assert_warns 'kernel_cmdline+="foo "'
    assert_warns 'kernel_cmdline+=" foo"'
    assert_warns 'kernel_cmdline+=" foo \"bar\""'
    # An empty string "" before or after the value must not hide missing whitespace.
    assert_warns 'kernel_cmdline+=" ""foo"'
    assert_warns 'kernel_cmdline+=" foo bar"""'

    # Properly padded values are not reported.
    assert_silent 'kernel_cmdline+=" foo "'
    assert_silent $'kernel_cmdline+="\tfoo\t"'
    assert_silent 'kernel_cmdline+=""'
    assert_silent 'kernel_cmdline+=" foo \"bar\" "'
    assert_silent "kernel_cmdline+=' dyndbg=\"func fw_log_firmware_info +p\" '"
    assert_silent '#kernel_cmdline+="foo"'
    # Concatenated strings and empty strings are not mistaken for the closing quote.
    assert_silent 'kernel_cmdline+=" foo "" bar "'
    assert_silent 'kernel_cmdline+=" foo bar"" "'
    assert_silent 'kernel_cmdline+=" foo """'
}

# shellcheck disable=SC1090
. "$testdir"/test-functions
