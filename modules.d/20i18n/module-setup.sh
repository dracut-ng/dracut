#!/bin/bash

# called by dracut
check() {
    [[ "$mount_needs" ]] && return 1

    require_binaries loadkeys setfont || return 1

    return 0
}

# called by dracut
install() {
    declare -A KEYMAPS

    if dracut_module_included "systemd"; then
        unset FONT
        unset KEYMAP
        # shellcheck disable=SC1090
        [[ -f "${dracutsysrootdir-}"/etc/vconsole.conf ]] && . "${dracutsysrootdir-}"/etc/vconsole.conf
    fi

    KBDSUBDIRS=(consolefonts consoletrans keymaps unimaps)
    DEFAULT_FONT="${i18n_default_font:-eurlatgr}"
    I18N_CONF="/etc/locale.conf"
    VCONFIG_CONF="/etc/vconsole.conf"

    findkeymap() {
        local -a MAPS
        local MAPNAME
        local INCLUDES
        local MAP
        local CMD
        local FN

        if [[ -f $1 ]]; then
            MAPS=("$1")
        else
            MAPNAME=${1%.map*}

            mapfile -t -d '' MAPS < <(
                find "${dracutsysrootdir-}${kbddir}"/keymaps/ \( -type f -o -type l \) \( -name "${MAPNAME}" -o -name "${MAPNAME}.map*" \) -print0
            )
        fi

        for MAP in "${MAPS[@]}"; do
            [[ -f $MAP ]] || continue
            [[ -v KEYMAPS["$MAP"] ]] && continue

            KEYMAPS["$MAP"]=1

            case "$MAP" in
                *.gz) CMD="zgrep" ;;
                *.bz2) CMD="bzgrep" ;;
                *) CMD="grep" ;;
            esac

            readarray -t INCLUDES < <("$CMD" '^include ' "$MAP" | while read -r _ a _ || [ -n "$a" ]; do echo "${a//\"/}"; done)

            for INCL in "${INCLUDES[@]}"; do
                local -a FNS
                mapfile -t -d '' FNS < <(find "${dracutsysrootdir-}${kbddir}"/keymaps/ -type f -name "${INCL}*" -print0)
                for FN in "${FNS[@]}"; do
                    [[ -f $FN ]] || continue
                    [[ -v KEYMAPS["$FN"] ]] || findkeymap "$FN"
                done
            done
        done
    }

    # Function gathers variables from distributed files among the tree, maps to
    # specified names and prints the result in format "new-name=value".
    #
    # $@ = list in format specified below (BNF notation)
    #
    # <list> ::= <element> | <element> " " <list>
    # <element> ::= <conf-file-name> ":" <map-list>
    # <map-list> ::= <mapping> | <mapping> "," <map-list>
    # <mapping> ::= <src-var> "-" <dst-var> | <src-var>
    #
    # We assume no whitespace are allowed between symbols.
    # <conf-file-name> is a file holding <src-var> in your system.
    # <src-var> is a variable holding value of meaning the same as <dst-var>.
    # <dst-var> is a variable which will be set up inside initramfs.
    # If <dst-var> has the same name as <src-var> we can omit <dst-var>.
    #
    # Example:
    # /etc/conf.d/keymaps:KEYMAP,extended_keymaps-EXT_KEYMAPS
    # <list> = /etc/conf.d/keymaps:KEYMAP,extended_keymaps-EXT_KEYMAPS
    # <element> = /etc/conf.d/keymaps:KEYMAP,extended_keymaps-EXT_KEYMAPS
    # <conf-file-name> = /etc/conf.d/keymaps
    # <map-list> = KEYMAP,extended_keymaps-EXT_KEYMAPS
    # <mapping> = KEYMAP
    # <src-var> = KEYMAP
    # <mapping> = extended_keymaps-EXT_KEYMAPS
    # <src-var> = extended_keymaps
    # <dst-var> = EXT_KEYMAPS
    gather_vars() {
        local item map value

        for item in "$@"; do
            read -r -a item <<< "${item/:/ }"
            for map in ${item[1]//,/ }; do
                read -r -a map <<< "${map//-/ }"
                if [[ -f "${dracutsysrootdir-}${item[0]}" ]]; then
                    value=$(grep "^${map[0]}=" "${dracutsysrootdir-}${item[0]}")
                    value=${value#*=}
                    echo "${map[1]:-${map[0]}}=${value}"
                fi
                unset map
            done
        done
    }

    # Settings that the kernel_cmdline configuration option bakes into the
    # initramfs override the configuration files at boot, so install the
    # keymaps and fonts they name.
    # Returns success if any console setting was found.
    gather_cmdline_vars() {
        local _arg _found=''
        local -a _args

        read -r -a _args <<< "${kernel_cmdline-}"
        for _arg in "${_args[@]}"; do
            case "$_arg" in
                rd.vconsole.keymap=* | vconsole.keymap=*)
                    KEYMAP=${_arg#*=}
                    ;;
                rd.vconsole.keymap.ext=* | rd.vconsole.keymap_toggle=* | vconsole.keymap_toggle=*)
                    EXT_KEYMAPS+=" ${_arg#*=}"
                    ;;
                rd.vconsole.font=* | vconsole.font=*)
                    FONT=${_arg#*=}
                    ;;
                rd.vconsole.font.map=* | rd.vconsole.font_map=* | vconsole.font_map=*)
                    FONT_MAP=${_arg#*=}
                    ;;
                rd.vconsole.font.unimap=* | rd.vconsole.font_unimap=* | vconsole.font_unimap=*)
                    FONT_UNIMAP=${_arg#*=}
                    ;;
                *)
                    continue
                    ;;
            esac
            _found=1
        done
        [[ $_found ]]
    }

    install_base() {
        inst_multiple \
            loadkeys \
            setfont

        inst_multiple -o \
            kbd_mode \
            stty

        if [[ ${kbddir} != "/usr/share" ]]; then
            inst_dir /usr/share
            for _src in "${KBDSUBDIRS[@]}"; do
                [ ! -e "${initdir}/usr/share/${_src}" ] && ln -s "${kbddir}/${_src}" "${initdir}/usr/share/${_src}"
            done
        fi

        if dracut_module_included "systemd"; then
            # https://github.com/dracutdevs/dracut/issues/796
            [[ -f ${dracutsysrootdir-}${VCONFIG_CONF} ]] && inst_simple ${VCONFIG_CONF}
            # install locale.conf here, as install_local_i18n() is
            # skipped when i18n_install_all is set
            [[ -f ${dracutsysrootdir-}${I18N_CONF} ]] && inst_simple -H ${I18N_CONF}

            inst_rules 90-vconsole.rules

            if [[ -e "${dracutsysrootdir-}$systemdsystemunitdir"/systemd-vconsole-setup.service ]]; then
                inst_multiple -o \
                    "$systemdutildir"/systemd-vconsole-setup \
                    "$systemdsystemunitdir"/systemd-vconsole-setup.service \
                    "$systemdsystemunitdir"/sysinit.target.wants/systemd-vconsole-setup.service
            fi
        else
            inst "${moddir}"/console_init.sh /lib/udev/console_init
            inst_rules "${moddir}"/10-console.rules
            inst_hook cmdline 20 "${moddir}/parse-i18n.sh"
        fi
    }

    install_all_kbd() {
        local _src _line
        local -a _files

        for _src in "${KBDSUBDIRS[@]}"; do
            # an empty subdirectory leaves the glob unexpanded and makes
            # $DRACUT_CP fail on the literal pattern; skip the copy
            _files=("${dracutsysrootdir-}${kbddir}/$_src"/*)
            inst_dir "${kbddir}/$_src"
            [[ -e ${_files[0]} || -L ${_files[0]} ]] || continue
            $DRACUT_CP -L -t "${initdir}/${kbddir}/$_src" "${_files[@]}"
        done

        # remove unnecessary files
        rm -f -- "${initdir}${kbddir}/consoletrans/utflist"
        find "${initdir}${kbddir}/" -name README\* -exec rm -f {} +
        find "${initdir}${kbddir}/" -name '*.gz' -print -quit \
            | while read -r _line || [ -n "$_line" ]; do
                inst_multiple gzip
            done

        find "${initdir}${kbddir}/" -name '*.bz2' -print -quit \
            | while read -r _line || [ -n "$_line" ]; do
                inst_multiple bzip2
            done
    }

    # get a command to decompress the given file
    get_decompress_cmd() {
        case "$1" in
            *.gz) echo 'gzip -f -d' ;;
            *.bz2) echo 'bzip2 -d' ;;
            *.xz) echo 'xz -f -d' ;;
            *.zst) echo 'zstd -f -d ' ;;
        esac
    }

    # install function decompressing the target and handling symlinks
    # $@ = list of compressed (gz or bz2) files or symlinks pointing to such files
    #
    # Function install targets in the same paths inside overlay but decompressed
    # and without extensions (.gz, .bz2).
    inst_decompress() {
        local _src _cmd

        for _src in "$@"; do
            _cmd=$(get_decompress_cmd "${_src}")
            [[ -z ${_cmd} ]] && return 1
            inst_simple "${_src}"
            # Decompress with chosen tool.  We assume that tool changes name e.g.
            # from 'name.gz' to 'name'.
            ${_cmd} "${initdir}${_src#"${dracutsysrootdir-}"}"
        done
    }

    # It's similar to above, but if file is not compressed, performs standard
    # install.
    # $@ = list of files
    inst_opt_decompress() {
        local _src

        for _src in "$@"; do
            inst_decompress "${_src}" || inst "${_src}"
        done
    }

    install_local_i18n() {
        local map
        local maplink

        # shellcheck disable=SC2086
        eval "$(gather_vars ${i18n_vars})"
        # shellcheck disable=SC1090
        [ -f "${dracutsysrootdir-}"$I18N_CONF ] && . "${dracutsysrootdir-}"$I18N_CONF
        # shellcheck disable=SC1090
        [ -f "${dracutsysrootdir-}"$VCONFIG_CONF ] && . "${dracutsysrootdir-}"$VCONFIG_CONF
        gather_cmdline_vars

        # with systemd, locale.conf is already installed by install_base()
        if ! dracut_module_included "systemd" || [[ ! -f ${dracutsysrootdir-}${I18N_CONF} ]]; then
            mksubdirs "${initdir}"${I18N_CONF}
            print_vars LC_ALL LANG >> "${initdir}"${I18N_CONF}
        fi

        shopt -q -s nocasematch
        if [[ ${UNICODE} ]]; then
            if [[ ${UNICODE} == YES || ${UNICODE} == 1 ]]; then
                UNICODE=1
            elif [[ ${UNICODE} == NO || ${UNICODE} == 0 ]]; then
                UNICODE=0
            else
                UNICODE=''
            fi
        fi
        if [[ ! ${UNICODE} && ${LANG} =~ .*\.UTF-?8 ]]; then
            UNICODE=1
        fi
        shopt -q -u nocasematch

        # openSUSE user may have KEYMAP set to something like ".gz"
        KEYMAP=${KEYMAP/.gz/}

        # KEYTABLE is a bit special - it defines base keymap name and UNICODE
        # determines whether non-UNICODE or UNICODE version is used

        if [[ ${KEYTABLE} ]]; then
            if [[ ${UNICODE} == 1 ]]; then
                [[ ${KEYTABLE} =~ .*\.uni.* ]] || KEYTABLE=${KEYTABLE%.map*}.uni
            fi
            KEYMAP=${KEYTABLE}
        fi

        # I'm not sure of the purpose of UNIKEYMAP and GRP_TOGGLE.  They were in
        # original redhat-i18n module.  Anyway it won't hurt.
        EXT_KEYMAPS+=\ ${UNIKEYMAP}\ ${GRP_TOGGLE}

        [[ ${KEYMAP} ]] || {
            dinfo 'No KEYMAP configured.'
            return 1
        }

        findkeymap "${KEYMAP}"

        for map in ${EXT_KEYMAPS}; do
            ddebug "Adding extra map: ${map}"
            findkeymap "${map}"
        done

        for keymap in "${!KEYMAPS[@]}"; do
            if [[ -L ${keymap} ]]; then
                maplink=$(readlink -f "${keymap}")
                # skip symlinked directories
                [[ -d ${maplink} ]] && continue

                inst_opt_decompress "${maplink}"
                # create new symlink to decompressed keymap
                maplink=${maplink%.gz}
                keymap=${keymap%.gz}
                ln -srn "${initdir}${maplink#"${dracutsysrootdir-}"}" "${initdir}${keymap#"${dracutsysrootdir-}"}"
            else
                inst_opt_decompress "${keymap}"
            fi
        done

        inst_opt_decompress "${kbddir}"/consolefonts/"${DEFAULT_FONT}".*

        if [[ ${FONT} ]] && [[ ${FONT} != "${DEFAULT_FONT}" ]]; then
            if [[ -f "${kbddir}"/consolefonts/"${FONT}" ]]; then
                inst_opt_decompress "${kbddir}"/consolefonts/"${FONT}"
            else
                FONT=${FONT%.psf*}
                inst_opt_decompress "${kbddir}"/consolefonts/"${FONT}".*
            fi
        fi

        if [[ ${FONT_MAP} ]]; then
            FONT_MAP=${FONT_MAP%.trans}
            # There are three different formats that setfont supports
            inst_simple "${kbddir}"/consoletrans/"${FONT_MAP}" \
                || inst_simple "${kbddir}"/consoletrans/"${FONT_MAP}".trans \
                || inst_simple "${kbddir}"/consoletrans/"${FONT_MAP}"_to_uni.trans \
                || dwarn "Could not find FONT_MAP ${FONT_MAP}!"
        fi

        if [[ ${FONT_UNIMAP} ]]; then
            FONT_UNIMAP=${FONT_UNIMAP%.uni}
            inst_simple "${kbddir}"/unimaps/"${FONT_UNIMAP}".uni
        fi

        if ! dracut_module_included "systemd"; then
            mksubdirs "${initdir}"${VCONFIG_CONF}
            print_vars KEYMAP EXT_KEYMAPS UNICODE FONT FONT_MAP FONT_UNIMAP >> "${initdir}"${VCONFIG_CONF}
        fi

        return 0
    }

    # check that the given directory contains all kbd data subdirectories
    is_kbddir() {
        local dir

        for dir in "${KBDSUBDIRS[@]}"; do
            [[ -d "${dracutsysrootdir-}$1/${dir}" ]] || return 1
        done
        return 0
    }

    checks() {
        for kbddir in ${kbddir} /usr/lib/kbd /lib/kbd /usr/share /usr/share/kbd; do
            is_kbddir "${kbddir}" && break
            kbddir=''
        done

        [[ "$kbddir" ]] || return 1

        # Without any console configuration, install_local_i18n falls back
        # to installing all keymaps and fonts.
        [[ ! $hostonly || ${i18n_vars-} ]] \
            || [[ -f ${dracutsysrootdir-}$I18N_CONF ]] \
            || [[ -f ${dracutsysrootdir-}$VCONFIG_CONF ]] \
            || (gather_cmdline_vars) \
            || dwarn "No $VCONFIG_CONF, $I18N_CONF or i18n_vars found, installing all keymaps and fonts."
        return 0
    }

    if checks; then
        install_base

        if [[ $hostonly ]] && ! [[ ${i18n_install_all} == "yes" ]]; then
            install_local_i18n || install_all_kbd
        else
            install_all_kbd
        fi
    fi
}
