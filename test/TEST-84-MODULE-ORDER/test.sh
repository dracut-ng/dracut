#!/usr/bin/env bash
# This file is part of dracut.
# SPDX-License-Identifier: GPL-2.0-or-later
set -eu

# shellcheck disable=SC2034
TEST_DESCRIPTION="dracut module before/after ordering"

test_setup() {
    mkdir -p "$TESTDIR/dracut" "$TESTDIR/conf" "$TESTDIR/tmp"
    ln -s "$PKGLIBDIR/dracut-functions.sh" "$TESTDIR/dracut/dracut-functions.sh"
    ln -s "$PKGLIBDIR/dracut-logger.sh" "$TESTDIR/dracut/dracut-logger.sh"
    ln -s "$PKGLIBDIR/dracut-module-order" "$TESTDIR/dracut/dracut-module-order"
    ln -s "$testdir/TEST-81-MODULE-ORDER/modules.d" "$TESTDIR/dracut/modules.d"
}

run_dracut() {
    local _modules_d=${MODULES_D:-modules.d}
    if [[ $_modules_d != /* ]]; then
        _modules_d="$testdir/TEST-81-MODULE-ORDER/$_modules_d"
    fi
    ln -sfn "$_modules_d" "$TESTDIR/dracut/modules.d"
    DRACUT_INSTALL=true DRACUT_LDCONFIG=true dracutbasedir="$TESTDIR/dracut" \
        "$DRACUT" \
        --conf /dev/null \
        --confdir "$TESTDIR/conf" \
        --tmpdir "$TESTDIR/tmp" \
        --kver test \
        --no-kernel \
        --no-hostonly \
        --no-early-microcode \
        "$@"
}

run_unit_dracut() {
    MODULES_D="$TESTDIR/unit-modules.d" run_dracut "$@"
}

reset_modules() {
    rm -rf "$TESTDIR/unit-modules.d"
    mkdir -p "$TESTDIR/unit-modules.d"
}

make_module() {
    local _name=$1
    local _config=${2-}
    local _depends=${3-}
    local _module_name=${_name#[0-9][0-9]}
    local _moddir="$TESTDIR/unit-modules.d/$_name"

    mkdir -p "$_moddir"
    {
        printf 'check() {\n    return 255\n}\n\n'
        printf 'cmdline() {\n    printf " %s"\n}\n' "$_module_name"
    } > "$_moddir/module-setup.sh"
    if (($# >= 3)); then
        {
            printf '\ndepends() {\n    echo "%s" >> "%s/depends-order"\n' \
                "$_module_name" "$TESTDIR"
            if [[ -n $_depends ]]; then
                printf '    echo "%s"\n' "$_depends"
            fi
            printf '}\n'
        } >> "$_moddir/module-setup.sh"
    fi
    if (($# >= 2)); then
        # Do not append a newline, also covering a final unterminated line.
        printf '%s' "$_config" > "$_moddir/module.conf"
    fi
}

assert_order() {
    local _description=$1
    local _modules=$2
    local _expected=$3
    local _actual

    if ! _actual=$(run_unit_dracut --print-cmdline --no-hostonly --modules "$_modules"); then
        echo "$_description: dracut failed" >&2
        return 1
    fi
    if [[ $_actual != "$_expected" ]]; then
        echo "$_description: expected '$_expected', got '$_actual'" >&2
        return 1
    fi
}

assert_order_failure() {
    local _description=$1
    local _modules=$2
    local _expected_error=$3

    if run_unit_dracut --no-compress --modules "$_modules" \
        "$TESTDIR/failure.img" > "$TESTDIR/failure.log" 2>&1; then
        echo "$_description: ordering unexpectedly succeeded" >&2
        return 1
    fi
    if ! grep -F -- "$_expected_error" "$TESTDIR/failure.log"; then
        echo "$_description: expected error containing '$_expected_error'" >&2
        return 1
    fi
}

test_run() {
    local actual depends_order
    set -x

    actual=$(run_dracut --print-cmdline --no-hostonly \
        --modules "test-order-a test-order-b test-order-c test-order-d")
    [[ $actual == " b c a d" ]]

    # Unordered modules are ordered by name.
    actual=$(run_dracut --print-cmdline --no-hostonly \
        --modules "test-order-c test-order-d")
    [[ $actual == " c d" ]]

    # 90-99 numbered modules run after normal modules.
    actual=$(run_dracut --print-cmdline --no-hostonly \
        --modules "test-order-numeric-a test-order-numeric-b")
    [[ $actual == " numeric-b numeric-a" ]]

    # Synchronization points provide first and last ordering boundaries;
    # incomparable modules beyond a boundary sort by name.
    actual=$(run_dracut --print-cmdline --no-hostonly \
        --modules "test-order-early test-order-numeric-b test-order-numeric-a test-order-late")
    [[ $actual == " early numeric-b late numeric-a" ]]

    : > "$TESTDIR/config-order"
    : > "$TESTDIR/install-order"
    actual=$(run_dracut --no-compress --show-modules \
        --modules "test-order-a test-order-b test-order-c test-order-d" \
        "$TESTDIR/initramfs.img")
    [[ $actual == $'test-order-b\ntest-order-c\ntest-order-a\ntest-order-d' ]]
    [[ $(< "$TESTDIR/config-order") == $'test-order-b\ntest-order-c\ntest-order-a\ntest-order-d' ]]
    [[ $(< "$TESTDIR/install-order") == $'test-order-b\ntest-order-c\ntest-order-a\ntest-order-d' ]]
    [[ ! -e $TESTDIR/config-was-executed ]]

    if MODULES_D=modules-cycle.d run_dracut --no-compress \
        --modules "test-order-cycle-a test-order-cycle-b" \
        "$TESTDIR/cycle.img" > "$TESTDIR/cycle.log" 2>&1; then
        echo "dracut accepted a module ordering cycle" >&2
        return 1
    fi
    grep -F "Module ordering dependency cycle detected" "$TESTDIR/cycle.log"
    grep -F "test-order-cycle-a" "$TESTDIR/cycle.log"
    grep -F "test-order-cycle-b" "$TESTDIR/cycle.log"

    run_dracut --no-compress \
        --modules "test-order-invalid" \
        "$TESTDIR/unknown-directive.img" > "$TESTDIR/unknown-directive.log" 2>&1
    grep -F "Unknown directive 'Sideways'" "$TESTDIR/unknown-directive.log"

    reset_modules
    make_module 10beta
    make_module 90alpha
    assert_order "90-99 modules run after normal modules" "alpha beta" " beta alpha"

    reset_modules
    make_module 00zeta
    make_module 10beta
    make_module 90alpha
    make_module 19charlie
    make_module 20echo
    make_module 50delta
    make_module 80theta
    make_module 99epsilon
    make_module unnumbered
    assert_order "numeric boundaries and module names determine default order" \
        "zeta beta charlie echo delta theta alpha epsilon unnumbered" \
        " zeta beta charlie delta echo theta unnumbered alpha epsilon"

    reset_modules
    make_module 00omega
    make_module 50alpha
    make_module 10zeta
    make_module 90beta
    assert_order "module.conf-free prefixes only map boundaries" \
        "omega alpha zeta beta" " omega alpha zeta beta"

    reset_modules
    make_module 00zeta ""
    make_module 90alpha ""
    make_module middle ""
    assert_order "module.conf modules ignore numeric boundary mapping" \
        "zeta alpha middle" " alpha middle zeta"

    reset_modules
    make_module 90early $'[Order]\nBefore=first'
    make_module 00late $'[Order]\nAfter=last'
    make_module middle
    assert_order "explicit module.conf boundaries override ignored numeric prefixes" \
        "early late middle" " early middle late"

    reset_modules
    make_module 00other ""
    make_module 50middle ""
    make_module 99a $'[Order]\nBefore=first'
    assert_order "Before=first runs before modules with unrelated module.conf" \
        "a other middle" " a middle other"

    reset_modules
    make_module 99a $'[Order]\nBefore=first'
    make_module 50x $'[Order]\nBefore=a'
    make_module 00other ""
    make_module middle
    assert_order "only ordered predecessors run before Before=first" \
        "x a other middle" " x a middle other"

    reset_modules
    make_module 99a $'[Order]\nBefore=first'
    make_module 50b $'[Order]\nBefore=a'
    make_module 40c $'[Order]\nBefore=b'
    make_module middle
    assert_order "transitive predecessors stay before Before=first" \
        "c b a middle" " c b a middle"

    reset_modules
    make_module 00z $'[Order]\nAfter=last'
    make_module 00y $'[Order]\nAfter=z'
    make_module middle
    make_module other ""
    assert_order "After=last runs after normal modules" \
        "z y middle other" " middle other z y"

    reset_modules
    make_module 90last-module
    make_module consumer $'[Order]\nAfter=last-module'
    make_module middle
    assert_order "late numeric modules carry their successors" \
        "last-module consumer middle" " middle last-module consumer"

    reset_modules
    make_module 20alpha $'[Order]\nBefore=first'
    make_module 10beta $'[Order]\nBefore=first'
    make_module middle
    assert_order "incomparable Before=first modules sort by name" \
        "alpha beta middle" " alpha beta middle"

    reset_modules
    make_module 10alpha $'[Order]\nBefore=first'
    make_module 20beta $'[Order]\nBefore=first\nBefore=alpha'
    make_module middle
    assert_order "explicit Before orders multiple Before=first modules" \
        "alpha beta middle" " beta alpha middle"

    reset_modules
    make_module 20alpha $'[Order]\nAfter=last'
    make_module 10beta $'[Order]\nAfter=last'
    make_module middle
    assert_order "incomparable After=last modules sort by name" \
        "alpha beta middle" " middle alpha beta"

    reset_modules
    make_module 10alpha $'[Order]\nAfter=last\nAfter=beta'
    make_module 20beta $'[Order]\nAfter=last'
    make_module middle
    assert_order "explicit After orders multiple After=last modules" \
        "alpha beta middle" " middle beta alpha"

    reset_modules
    make_module 00late-module $'[Order]\nAfter=last'
    make_module 99early-module $'[Order]\nBefore=first'
    make_module middle
    assert_order "explicit synchronization dependencies override numeric prefixes" \
        "late-module early-module middle" " early-module middle late-module"

    reset_modules
    make_module early $'[Order]\nBefore=first\nAfter=other'
    make_module other $'[Order]\nAfter=first'
    assert_order_failure "early modules cannot be ordered after normal modules" \
        "early" "Module ordering dependency cycle detected"

    reset_modules
    make_module first
    assert_order_failure "first is reserved for ordering synchronization" \
        "first" "reserved for ordering synchronization"

    reset_modules
    make_module last
    assert_order_failure "last is reserved for ordering synchronization" \
        "last" "reserved for ordering synchronization"

    reset_modules
    make_module selected "" ""
    make_module unselected "" "missing"
    : > "$TESTDIR/depends-order"
    assert_order "unselected modules do not evaluate depends()" \
        "selected" " selected"
    depends_order=$(< "$TESTDIR/depends-order")
    if [[ $depends_order != "selected" ]]; then
        echo "unselected modules evaluated depends()" >&2
        return 1
    fi

    reset_modules
    make_module provider "" ""
    make_module consumer "" "provider"
    : > "$TESTDIR/depends-order"
    assert_order "depends() output does not affect module ordering" \
        "consumer" " consumer provider"
    depends_order=$(< "$TESTDIR/depends-order")
    if [[ $depends_order != $'consumer\nprovider' ]]; then
        echo "new dependencies were not evaluated in fixed graph order" >&2
        return 1
    fi

    reset_modules
    make_module 90late-provider
    make_module 10early-consumer "" "late-provider"
    assert_order "depends() output does not override numeric boundaries" \
        "early-consumer" " early-consumer late-provider"

    reset_modules
    make_module provider $'[Order]\nAfter=last'
    make_module consumer "" "provider"
    assert_order "explicit ordering remains independent of depends()" \
        "consumer" " consumer provider"

    reset_modules
    make_module provider "" ""
    make_module consumer $'[Order]\nAfter=provider' "provider"
    : > "$TESTDIR/depends-order"
    assert_order "explicit After controls module ordering independently of depends()" \
        "consumer provider" " provider consumer"
    depends_order=$(< "$TESTDIR/depends-order")
    if [[ $depends_order != $'provider\nconsumer' ]]; then
        echo "depends() was not called in graph order" >&2
        return 1
    fi

    reset_modules
    make_module include-a "" "include-b"
    make_module include-b "" "include-a"
    assert_order "depends() inclusion cycles terminate without an ordering cycle" \
        "include-a" " include-a include-b"

    reset_modules
    make_module broken "" "missing"
    assert_order_failure "modules with uninstallable dependencies are rejected" \
        "broken" "depends on module 'missing'"

    reset_modules
    make_module a
    make_module b
    make_module c
    make_module d
    assert_order "unnumbered modules are ordered by name" "c d" " c d"

    make_module a $'[Metadata]\nSideways=ignored outside the Order section\n\n[Order]\n# Repeated directives and unselected modules are harmless.\n; Semicolon comments are also ignored.\nAfter=c missing\nAfter=c\nAfter=$(touch "$TESTDIR/config-was-executed")'
    make_module b $'[Order]\nBefore = \\\n# Comments following a continuation are ignored.\nc'
    assert_order "Before and After assignments form a stable topological order" \
        "a b c d" " b c a d"
    if [[ -e $TESTDIR/config-was-executed ]]; then
        echo "module.conf was executed as shell code" >&2
        return 1
    fi

    reset_modules
    make_module a
    make_module cycle-a $'[Order]\nBefore=cycle-b'
    make_module cycle-b $'[Order]\nBefore=cycle-a'
    assert_order_failure "ordering cycles in unselected modules are rejected" \
        "a" "cycle-a cycle-b"

    reset_modules
    make_module invalid $'[Order]\nSideways=c'
    assert_order "unknown Order directives do not abort ordering" "invalid" " invalid"
    run_unit_dracut --no-compress --modules invalid \
        "$TESTDIR/unknown.img" > "$TESTDIR/unknown.log" 2>&1
    grep -F "Unknown directive 'Sideways'" "$TESTDIR/unknown.log"

    reset_modules
    make_module a
    make_module reset $'[Order]\nBefore=a\nBefore='
    assert_order "empty assignments reset the dependency list" "a reset" " a reset"
}

. "$testdir"/test-functions
