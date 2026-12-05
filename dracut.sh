#!/bin/bash -p
#
# Generator script for a dracut initramfs

# Copyright 2005-2013 Red Hat, Inc.  All rights reserved.
#
# This program is free software; you can redistribute it and/or modify
# it under the terms of the GNU General Public License as published by
# the Free Software Foundation; either version 2 of the License, or
# (at your option) any later version.
#
# This program is distributed in the hope that it will be useful,
# but WITHOUT ANY WARRANTY; without even the implied warranty of
# MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
# GNU General Public License for more details.
#
# You should have received a copy of the GNU General Public License
# along with this program.  If not, see <http://www.gnu.org/licenses/>.
#

# functions in this file are meant to be internal to dracut and
# not meant to be exposed to dracut modules.
# Please do not use functions from this file in your dracut module
# Only use functions from dracut-functions.sh

DRACUT_VERSION="113"

unset BASH_ENV
unset GZIP

# Verify bash version, current minimum is 4
if ((BASH_VERSINFO[0] < 4)); then
    printf "%s\n" "dracut[F]: dracut requires at least Bash 4." >&2
    exit 1
fi

# store for logging
dracut_args=("$@")
dracut_cmd=$(readlink -f "$0")
readonly dracut_cmd

set -o pipefail

# below we sometimes cd, which causes problems if we're building an UKI
# and relative paths are passed on to us. Store the pwd before we do anything.
pwd=$(pwd)
path_rel_to_abs() {
    for var in "$@"; do
        if [[ $var == /* ]]; then
            echo "$var"
        else
            echo "$pwd/$var"
        fi
    done
}

usage() {
    #                                                   80x25 linebreak here ^
    cat << EOF
Usage: $dracut_cmd [OPTION]... [<initramfs> [<kernel-version>]]

Version: $DRACUT_VERSION

Creates initial ramdisk images for preloading modules

  -h, --help  Display all options

If a [LIST] has multiple arguments, then you have to put these in quotes.

For example:

    # dracut --add-drivers "module1 module2"  ...

EOF
}

long_usage() {
    #                                                   80x25 linebreak here ^
    cat << EOF
Usage: $dracut_cmd [OPTION]... [<initramfs> [<kernel-version>]]

Version: $DRACUT_VERSION

Creates initial ramdisk images for preloading modules

  --kver [VERSION]      Set kernel version to [VERSION].
  -f, --force           Overwrite existing initramfs file.
  [OUTPUT_FILE] --rebuild
                        Append the current arguments to those with which the
                         input initramfs image was built. This option helps in
                         incrementally building the initramfs for testing.
                         If optional [OUTPUT_FILE] is not provided, the input
                         initramfs provided to rebuild will be used as output
                         file.
  -a, --add [LIST]      Add a space-separated list of dracut modules.
  --force-add [LIST]    Force to add a space-separated list of dracut modules
                         to the default set of modules, when -H is specified.
  -o, --omit [LIST]     Omit a space-separated list of dracut modules.
  --prefer [LIST]       Specify a space-separated list of dracut modules that
                         will be added if their preconditions are met.
  -m, --modules [LIST]  Specify a space-separated list of dracut modules to
                         call when building the initramfs. Modules are located
                         in /usr/lib/dracut/modules.d.
                         This option forces dracut to only include the specified
                         dracut modules.
                         In most cases the --add option is what you want to use.
  --add-drivers [LIST]  Specify a space-separated list of kernel
                         modules to add to the initramfs.
  --force-drivers [LIST]
                        Specify a space-separated list of kernel
                         modules to add to the initramfs and make sure they
                         are tried to be loaded via modprobe same as passing
                         rd.driver.pre=DRIVER kernel parameter.
  --omit-drivers [LIST] Specify a space-separated list of kernel
                         modules not to add to the initramfs.
  -d, --drivers [LIST]  Specify a space-separated list of kernel modules to
                         exclusively include in the initramfs.
  --filesystems [LIST]  Specify a space-separated list of kernel filesystem
                         modules to exclusively include in the generic
                         initramfs.
  -k, --kmoddir [DIR]   Specify the directory where to look for kernel
                         modules.
  --fwdir [DIR]         Specify additional colon-separated list of directories
                         where to look for firmware files.
  --libdirs [LIST]      Specify a space-separated list of directories
                         where to look for libraries.
  --kernel-only         Only install kernel drivers and firmware files.
  --no-kernel           Do not install kernel drivers and firmware files.
  --print-cmdline       Print the kernel command line for the given disk layout.
  --early-microcode     Combine early microcode with ramdisk.
  --no-early-microcode  Do not combine early microcode with ramdisk.
  --kernel-cmdline [PARAMETERS]
                        Specify default kernel command line parameters. Despite
                         its name, this command only sets initrd parameters.
  --strip               Strip binaries in the initramfs.
  --aggressive-strip    Strip more than just debug symbol and sections,
                         for a smaller initramfs build. The --strip option must
                         also be specified.
  --nostrip             Do not strip binaries in the initramfs.
  --hardlink            Hardlink files in the initramfs.
  --nohardlink          Do not hardlink files in the initramfs.
  --prefix [DIR]        Prefix initramfs files with [DIR].
  --noprefix            Do not prefix initramfs files.
  --mdadmconf           Include local /etc/mdadm.conf file.
  --nomdadmconf         Do not include local /etc/mdadm.conf file.
  --lvmconf             Include local /etc/lvm/lvm.conf file.
  --nolvmconf           Do not include local /etc/lvm/lvm.conf file.
  --nvmf-nbft-mode [MODE]
                        Specify command line options for booting from NVMeoF.
                         (if nvmf module is included).
                         Allowed values: "match" (default), "static", or "nbft".
  --fscks [LIST]        Add a space-separated list of fsck helpers.
  --nofscks             Inhibit installation of any fsck helpers.
  --ro-mnt              Mount / and /usr read-only by default.
  -h, --help            This message.
  --debug               Output debug information of the build process.
  --profile             Output profile information of the build process.
  -L, --stdlog [0-6]    Specify logging level (to standard error)
                         0 - suppress any messages
                         1 - only fatal errors
                         2 - all errors
                         3 - warnings
                         4 - info
                         5 - debug info (here starts lots of output)
                         6 - trace info (and even more)
  -v, --verbose         Increase verbosity level.
  -q, --quiet           Decrease verbosity level.
  -c, --conf [FILE]     Specify configuration file to use.
                         Default: /etc/dracut.conf
  --confdir [DIR]       Specify configuration directory to use *.conf files
                         from. Default: /etc/dracut.conf.d
  --add-confdir [DIR]   Add an extra configuration directory to use *.conf
                         files from. If the directory is not existed, will
                         look for subdirectory under confdir.
  --tmpdir [DIR]        Temporary directory to be used instead of default
                         ${TMPDIR:-/var/tmp}.
  -r, --sysroot [DIR]   Specify sysroot directory to collect files from.
  -l, --local           Local mode. Use modules and executables from the
                         current working directory instead of the system-wide
                         install in /usr/lib/dracut/modules.d.
                         Useful when running dracut from a git checkout.
  -H, --hostonly        Host-only mode: Install only what is needed for
                         booting the local host instead of a generic host.
  -N, --no-hostonly     Disables host-only mode.
  --hostonly-mode [MODE]
                        Specify the host-only mode to use. [MODE] could be
                         one of "sloppy" or "strict". "sloppy" mode is used
                         by default.
                         In "sloppy" host-only mode, extra drivers and modules
                         will be installed, so minor hardware change won't make
                         the image unbootable (e.g. changed keyboard), and the
                         image is still portable among similar hosts.
                         With "strict" mode enabled, anything not necessary
                         for booting the local host in its current state will
                         not be included, and modules may do some extra job
                         to save more space. Minor change of hardware or
                         environment could make the image unbootable.
                         DO NOT use "strict" mode unless you know what you
                         are doing.
  --hostonly-cmdline    Store kernel command line arguments needed
                         in the initramfs.
  --no-hostonly-cmdline Do not store kernel command line arguments needed
                         in the initramfs.
  --no-hostonly-default-device
                        Do not generate implicit host devices like root,
                         swap, fstab, etc. Use "--mount" or "--add-device"
                         to explicitly add devices as needed.
  --hostonly-i18n       Install only needed keyboard and font files according
                         to the host configuration (default).
  --no-hostonly-i18n    Install all keyboard and font files available.
  --hostonly-nics [LIST]
                        Only enable listed NICs in the initramfs. The list can
                         be empty, so other modules can install only the
                         necessary network drivers.
  --persistent-policy [POLICY]
                        Use [POLICY] to address disks and partitions.
                         POLICY can be any directory name found in /dev/disk
                         (e.g. "by-uuid", "by-label"), or "mapper" to use
                         /dev/mapper device names (default).
  --fstab               Use /etc/fstab to determine the root device.
  --add-fstab [FILE]    Add file to the initramfs fstab.
  --mount "[DEV] [MP] [FSTYPE] [FSOPTS]"
                        Mount device [DEV] on mountpoint [MP] with filesystem
                         [FSTYPE] and options [FSOPTS] in the initramfs.
  --mount "[MP]"        Same as above, but [DEV], [FSTYPE] and [FSOPTS] are
                         determined by looking at the current mounts.
  --add-device "[DEV]"  Bring up [DEV] in initramfs.
  -i, --include [SOURCE] [TARGET]
                        Include the files in the SOURCE directory into the
                         Target directory in the final initramfs.
                        If SOURCE is a file, it will be installed to TARGET
                         in the final initramfs.
  -I, --install [LIST]  Install the space separated list of files into the
                         initramfs.
  --remove      [LIST]  Remove a space-separated list of files and directories
                         from the initramfs (supports globbing).
  --install-optional [LIST]
                        Install the space separated list of files into the
                         initramfs, if they exist.
  --gzip                Compress the generated initramfs using gzip.
                         This will be done by default, unless another
                         compression option or --no-compress is passed.
  --bzip2               Compress the generated initramfs using bzip2.
                         Make sure your kernel has bzip2 decompression support
                         compiled in, otherwise you will not be able to boot.
  --lzma                Compress the generated initramfs using lzma.
                         Make sure your kernel has lzma support compiled in,
                         otherwise you will not be able to boot.
  --xz                  Compress the generated initramfs using xz.
                         Make sure that your kernel has xz support compiled
                         in, otherwise you will not be able to boot.
  --lzo                 Compress the generated initramfs using lzop.
                         Make sure that your kernel has lzo support compiled
                         in, otherwise you will not be able to boot.
  --lz4                 Compress the generated initramfs using lz4.
                         Make sure that your kernel has lz4 support compiled
                         in, otherwise you will not be able to boot.
  --zstd                Compress the generated initramfs using Zstandard.
                         Make sure that your kernel has zstd support compiled
                         in, otherwise you will not be able to boot.
  --compress [COMPRESSION]
                        Compress the generated initramfs with the
                         passed compression program.  Make sure your kernel
                         knows how to decompress the generated initramfs,
                         otherwise you will not be able to boot.
  --compress-level [LEVEL]
                        Compression level passed to compression program.
  --no-compress         Do not compress the generated initramfs. This will
                         override any other compression options.
  --squash-compressor [COMPRESSION]
                        Specify the compressor and compressor specific options
                         used by mksquashfs if squash module is called when
                         building the initramfs.
  --enhanced-cpio       Attempt to reflink cpio file data using 3cpio/dracut-cpio.
  --list-modules        List all available dracut modules.
  -M, --show-modules    Print included module's name to standard output during
                         build.
  --keep                Keep the temporary initramfs for debugging purposes.
  --printsize           Print out the module install size.
  --printconfig         Print the computed configuration and exit.
  --sshkey [SSHKEY]     Add SSH key to initramfs (use with ssh-client module).
  --logfile [FILE]      Logfile to use (overrides configuration setting).
  --reproducible        Create reproducible images.
  --no-reproducible     Do not create reproducible images.
  --loginstall [DIR]    Log all files installed from the host to [DIR].
  --uefi                Create an UEFI executable with the kernel cmdline and
                         kernel combined.
  --ukify               Enables ukify.
  --no-uefi             Disables UEFI mode.
  --no-ukify            Disables ukify.
  --no-machineid        Affects the default output filename of the UEFI
                         executable, discarding the <MACHINE_ID> part.
  --uefi-stub [FILE]    Use the UEFI stub [FILE] to create an UEFI executable.
  --uefi-splash-image [FILE]
                        Use [FILE] as a splash image when creating an UEFI
                         executable. Requires bitmap (.bmp) image format.
  --uefi-signing-provider [PROVIDER]
                        Use [PROVIDER] as the OpenSSL provider when loading the
                         private key for signing the UEFI executable for
                         Secure Boot, or for producing PCR 11 signatures.
                         Optional parameter when using "systemd-sbsign" as the
                         signing tool. Incompatible with
                         --uefi-signing-engine.
  --uefi-signing-engine [ENGINE]
                        Use [ENGINE] as the legacy OpenSSL engine when loading
                         the private key for signing the UEFI executable for
                         Secure Boot, or for producing PCR 11 signatures.
                         Optional parameter when using "sbsign" or
                         "systemd-sbsign" as the signing tool. Incompatible
                         with --uefi-signing-provider. Engines are deprecated
                         from OpenSSL 3.0, prefer using --uefi-signing-provider
                         when possible.
  --uefi-cert-provider [PROVIDER]
                        Use [PROVIDER] as the OpenSSL provider when loading the
                         certificate for signing the UEFI executable for
                         Secure Boot, or for producing PCR 11 signatures.
                         Optional parameter when using "systemd-sbsign" as the
                         signing tool.
  --uefi-secureboot-tool [TOOL]
                        Use [TOOL] as the signing tool when signing the created
                         UEFI executable. Supported tools are "sbsign",
                         "pesign", and "systemd-sbsign". [TOOL] specified must
                         be installed first. If unset, a supported tool will
                         automatically be set based on the other Secure Boot
                         configuration set.
  --uefi-secureboot-cert [FILE/URI]
                        Use [FILE/URI] as the certificate to sign the created UEFI
                         executable. Requires a corresponding
                         --uefi-secureboot-key to be set in addition. Required
                         when using "sbsign", or "systemd-sbsign". May also be
                         a URI if using "systemd-sbsign" with
                         --uefi-cert-provider. If --uefi-secureboot-tool is
                         unset with --uefi-secureboot-key provided, "sbsign" is
                         inferred as the signing tool, unless
                         --uefi-signing-provider/engine or --uefi-cert-provider
                         is set, then "systemd-sbsign" is inferred.
  --uefi-secureboot-key [FILE/URI]
                        Use [FILE/URI] as the private key to sign the created
                         UEFI executable. Requires a corresponding certificate
                         to be set in addition. Required when using sbsign, or
                         "systemd-sbsign". May also be a URI if using
                         "systemd-sbsign" with --uefi-signing-provider/engine.
                         If --uefi-secureboot-tool is unset with
                         --uefi-secureboot-cert provided, "sbsign" is inferred
                         as the signing tool, unless
                         --uefi-signing-provider/engine or --uefi-cert-provider
                         is set, then "systemd-sbsign" is inferred.
  --uefi-secureboot-cert-name [NAME]
                        Use [NAME] as the certificate nickname in the NSS key
                         database to use when signing the created UEFI
                         executable. Required when using "pesign".
                         If --uefi-secureboot-tool is unset, "pesign" is
                         inferred as the signing tool.
  --uefi-secureboot-cert-dir [DIRECTORY]
                        The directory for the NSS key database to use when
                         signing the created UEFI executable. Optional when
                         using "pesign", and is set to the "pesign" default when
                         unset.
  --uefi-pcr-private-key [FILE/URI]
                        Use [FILE/URI] as the private part of a key pair,
                         that is used to produce a PCR 11 signature to embed
                         into the UEFI executable. May also be a URI, but only
                         if --uefi-signing-provider/engine is set. May be
                         specified multiple times.
  --uefi-pcr-public-key [FILE]
                        Use [FILE] as the public part of a key pair. Used to
                         produce a PCR 11 signature to embed into the UEFI
                         executable. If unset, a public key will
                         automatically be derived from --uefi-pcr_private_key
                         or --uefi-pcr-cert. May be multiple times, but must be
                         specified as many times as each
                         --uefi-pcr-private-key. The first specified or
                         derived public key will always be embedded in the UEFI
                         executable. Incompatible with --uefi-pcr-cert.
  --uefi-pcr-cert [FILE/URI]
                        Use [FILE/URI] as the corresponding certificate
                         of the private key. Used to produce a PCR 11
                         signature to embed into the UEFI executable. It can
                         be used in place of a public key, as it will be
                         automatically derived from the certificate.
                         May also be a URI, but only if a certificate provider
                         is set. May be specified multiple times, but must be
                         specified as many times as each
                         --uefi-pcr-private-key. A public key is automatically
                         derived from the first specified certificate and
                         embedded into the UEFI executable. Incompatible with
                         --uefi-pcr-public-key.
  --uefi-pcr-phases [PHASE_PATHS]
                        Use [PHASE_PATHS] as a comma-separated list of phase
                         paths to sign a policy for. Each path will be signed
                         with a provided --uefi-pcr-private-key in the same
                         order. Paths must contain valid names to phases,
                         i.e. "enter-initrd", "leave-initrd", "sysinit",
                         "ready", "shutdown", and "final". Paths must use colon
                         to signify phase transitions, i.e.
                         "enter-initrd:leave-initrd". May be specified multiple
                         times, but must be specified as many times as each
                         --uefi-pcr-private-key. If unset, the default of
                         "systemd-measure" is used.
  --uefi-pcr-policyref [NAME]
                        Use [NAME] as the policy reference name for the policy
                         specified with --uefi-pcr-phases in order. May be
                         specified multiple times, but must be specified as
                         many times as each --uefi-pcr-private-key. If unset,
                         policies defined with --uefi-pcr-phases (or
                         "systemd-measure" default) will remain with no
                         reference. Providing --uefi-pcr-policyref= will
                         explicitly set the policy with no reference name, and
                         is useful if the policy is not meant to have a
                         reference name. E.g. "systemd-creds" may only bind to
                         policies with no reference name.

  --uefi-pcr-banks [BANKS]
                        Use [BANKS] as a comma-separated list of TPM 2.0 banks
                         to use when producing a PCR 11 signature, e.g.
                         "sha1,sha256". A bank is either "sha1", "sha256",
                         "sha384" or "sha512". If unset, banks will be inferred
                         from the currently running system.
  --uefi-pcr-initrd-policy
                        Produce an additional PCR 11 signature that are only
                         satisfied from expected PCR values during the
                         "enter-initrd" phase, with policy reference "initrd".
                         This is a requirement for systemd to be able to
                         initialize NvPCR values from the embedded signature,
                         but may also be useful for binding a decryption key
                         to a PCR policy that is only valid for the initrd
                         phase of booting, e.g. the decryption key for the root
                         volume. This is the same as providing:
                         --uefi-pcr-phases=enter-initrd with
                         --uefi-pcr-policyref=initrd, given that
                         --uefi-pcr-private-key is the first provided, or
                         uses the same key as the first provided.
  --no-uefi-pcr-initrd-policy
                        Do not produce an additional PCR 11 signature that are
                         only satisfied from expected PCR values during the
                         "enter-initrd" phase.
  --kernel-image [FILE] Location of the kernel image.
  --sbat [PARAMETERS]   The SBAT parameters to be added to .sbat.
                         The string "sbat,1,SBAT Version,sbat,1,
                         https://github.com/rhboot/shim/blob/main/SBAT.md" is
                         already added by default.
  --regenerate-all      Regenerate all initramfs images at the default location
                         for the kernel versions found on the system.
  -p, --parallel        Use parallel processing if possible (currently only
                         supported --regenerate-all)
                         images simultaneously.
  --version             Display version.

If [LIST] has multiple arguments, then you have to put these in quotes.

For example:

    # dracut --add-drivers "module1 module2"  ...

EOF
}

long_version() {
    echo "dracut $DRACUT_VERSION"
}

# Fills up host_devs stack variable and makes sure there are no duplicates
push_host_devs() {
    local _dev
    for _dev in "$@"; do
        [[ -z $_dev ]] && continue
        [[ " ${host_devs[*]} " == *" $_dev "* ]] && continue
        host_devs+=("$_dev")
    done
}

# Fills up user_devs stack variable and makes sure there are no duplicates
push_user_devs() {
    local _dev
    for _dev in "$@"; do
        [[ -z $_dev ]] && continue
        [[ " ${user_devs[*]} " == *" $_dev "* ]] && continue
        user_devs+=("$_dev")
    done
}

check_conf_file() {
    if grep -H -e '^[^#]*[+]=\("[^ ]\|.*[^ ]"\)' "$@"; then
        printf '\ndracut[W]: <key>+=" <values> ": <values> should have surrounding white spaces!\n' >&2
        printf 'dracut[W]: This will lead to unwanted side effects! Please fix the configuration file.\n\n' >&2
    fi
}

dropindirs_sort() {
    local suffix=$1
    shift
    local -a files
    local f d

    for d in "$@"; do
        for i in "$d/"*"$suffix"; do
            if [[ -e $i ]]; then
                printf "%s\n" "${i##*/}"
            fi
        done
    done | sort -Vu | {
        readarray -t files

        for f in "${files[@]}"; do
            for d in "$@"; do
                if [[ -e "$d/$f" ]]; then
                    printf "%s\n" "$d/$f"
                    continue 2
                fi
            done
        done
    }
}

rearrange_params() {
    # Workaround -i, --include taking 2 arguments
    newat=()
    for i in "$@"; do
        if [[ $i == "-i" ]] || [[ $i == "--include" ]]; then
            newat+=("++include") # Replace --include by ++include
        else
            newat+=("$i")
        fi
    done
    set -- "${newat[@]}" # Set new $@

    TEMP=$(
        unset POSIXLY_CORRECT
        getopt \
            -o "a:m:o:d:I:k:c:r:L:fvqlHhMNp" \
            --long kver: \
            --long add: \
            --long force-add: \
            --long add-drivers: \
            --long force-drivers: \
            --long omit-drivers: \
            --long prefer: \
            --long modules: \
            --long omit: \
            --long drivers: \
            --long filesystems: \
            --long install: \
            --long install-optional: \
            --long fwdir: \
            --long libdirs: \
            --long fscks: \
            --long add-fstab: \
            --long mount: \
            --long device: \
            --long add-device: \
            --long nofscks \
            --long ro-mnt \
            --long kmoddir: \
            --long conf: \
            --long confdir: \
            --long add-confdir: \
            --long tmpdir: \
            --long sysroot: \
            --long stdlog: \
            --long compress: \
            --long compress-level: \
            --long squash-compressor: \
            --long prefix: \
            --long rebuild: \
            --long force \
            --long kernel-only \
            --long no-kernel \
            --long print-cmdline \
            --long kernel-cmdline: \
            --long strip \
            --long aggressive-strip \
            --long nostrip \
            --long hardlink \
            --long nohardlink \
            --long noprefix \
            --long mdadmconf \
            --long nomdadmconf \
            --long lvmconf \
            --long nolvmconf \
            --long nvmf-nbft-mode: \
            --long debug \
            --long profile \
            --long sshkey: \
            --long logfile: \
            --long verbose \
            --long quiet \
            --long local \
            --long hostonly \
            --long host-only \
            --long no-hostonly \
            --long no-host-only \
            --long hostonly-mode: \
            --long hostonly-cmdline \
            --long no-hostonly-cmdline \
            --long no-hostonly-default-device \
            --long persistent-policy: \
            --long fstab \
            --long help \
            --long bzip2 \
            --long lzma \
            --long xz \
            --long lzo \
            --long lz4 \
            --long zstd \
            --long no-compress \
            --long gzip \
            --long enhanced-cpio \
            --long list-modules \
            --long show-modules \
            --long keep \
            --long printsize \
            --long printconfig \
            --long regenerate-all \
            --long parallel \
            --long noimageifnotneeded \
            --long early-microcode \
            --long no-early-microcode \
            --long reproducible \
            --long no-reproducible \
            --long loginstall: \
            --long uefi \
            --long ukify \
            --long no-uefi \
            --long no-ukify \
            --long uefi-stub: \
            --long uefi-splash-image: \
            --long uefi-signing-provider: \
            --long uefi-signing-engine: \
            --long uefi-cert-provider: \
            --long uefi-secureboot-tool: \
            --long uefi-secureboot-cert: \
            --long uefi-secureboot-key: \
            --long uefi-secureboot-cert-name: \
            --long uefi-secureboot-cert-dir: \
            --long uefi-pcr-private-key: \
            --long uefi-pcr-public-key: \
            --long uefi-pcr-cert: \
            --long uefi-pcr-phases: \
            --long uefi-pcr-policyref: \
            --long uefi-pcr-banks: \
            --long uefi-pcr-initrd-policy \
            --long no-uefi-pcr-initrd-policy \
            --long kernel-image: \
            --long sbat: \
            --long no-hostonly-i18n \
            --long hostonly-i18n \
            --long hostonly-nics: \
            --long no-machineid \
            --long version \
            --long remove: \
            -- "$@"
    )

    # shellcheck disable=SC2181
    if (($? != 0)); then
        usage
        exit 1
    fi
}

verbosity_mod_l=0
unset kernel
unset outfile

rearrange_params "$@"
eval set -- "$TEMP"

# parse command line args to check if '--rebuild' option is present
unset append_args_l
unset rebuild_file
while :; do
    if [ "$1" == "--" ]; then
        shift
        break
    fi
    if [ "$1" == "--rebuild" ]; then
        append_args_l="yes"
        rebuild_file="$2"
        if [ ! -e "$rebuild_file" ]; then
            echo "Image file '$rebuild_file', for rebuild, does not exist!"
            exit 1
        fi
        abs_rebuild_file=$(readlink -f "$rebuild_file") && rebuild_file="$abs_rebuild_file"
        shift
        continue
    fi
    shift
done

# get output file name and kernel version from command line arguments
while (($# > 0)); do
    case ${1%%=*} in
        ++include)
            shift 2
            ;;
        *)
            if ! [[ ${outfile+x} ]]; then
                outfile=$1
            elif ! [[ ${kernel+x} ]]; then
                kernel=$1
            else
                printf "\nUnknown arguments: %s\n\n" "$*" >&2
                usage
                exit 1
            fi
            ;;
    esac
    shift
done

# extract input image file provided with rebuild option to get previous parameters, if any
if [[ $append_args_l == "yes" ]]; then
    unset rebuild_param

    # determine resultant file
    if ! [[ $outfile ]]; then
        outfile=$rebuild_file
    fi

    if ! rebuild_param=$(lsinitrd "$rebuild_file" '*lib/dracut/build-parameter.txt'); then
        echo "Image '$rebuild_file' has no rebuild information stored"
        exit 1
    fi

    # prepend previous parameters to current command line args
    if [[ $rebuild_param ]]; then
        TEMP="$rebuild_param $TEMP"
        eval set -- "$TEMP"
        rearrange_params "$@"
    fi
fi

# Define variables that are exported later
add_dracutmodules=
add_fstab=
debug=
dracutmodules=
drivers=
fileloglvl=
filesystems=
force_add_dracutmodules=
fscks=
fstab_lines=()
fw_dir=
hostonly_cmdline=
kernel_only=
kmsgloglvl=
libdirs=
logfile=
loginstall=
lvmconf=
mdadmconf=
no_kernel=
nofscks=
omit_dracutmodules=
omit_drivers=
prefer_dracutmodules=
prefix=
ro_mnt=
squash_compress=
sshkey=
use_fstab=

unset PARMS_TO_STORE
PARMS_TO_STORE=""

eval set -- "$TEMP"

if [[ -n ${DRACUT_EXTRA_ARGS-} ]]; then
    mapfile -d '' _extra_args < <(xargs printf '%s\0' <<< "$DRACUT_EXTRA_ARGS" 2> /dev/null \
        || printf "%s\n" "dracut[W]: Ignoring malformed DRACUT_EXTRA_ARGS: $DRACUT_EXTRA_ARGS" >&2)
    set -- "${_extra_args[@]}" "$@"
    unset _extra_args
fi

while :; do
    case $1 in
        -h | --help)
            long_usage
            exit 0
            ;;
        --version)
            long_version
            exit 0
            ;;
        --tmpdir)
            tmpdir_l="$2"
            shift
            ;;
        -L | --stdlog)
            stdloglvl_l="$2"
            shift
            ;;
        --rebuild)
            if [[ $rebuild_file == "$outfile" ]]; then
                force=yes
            fi
            shift
            ;;
        -f | --force) force=yes ;;
        --debug) debug="yes" ;;
        --logfile)
            logfile_l="$2"
            shift
            ;;
        -v | --verbose) ((verbosity_mod_l++)) ;;
        -q | --quiet) ((verbosity_mod_l--)) ;;
        --regenerate-all) regenerate_all_l="yes" ;;
        -p | --parallel) parallel_l="yes" ;;
        --printsize) printsize="yes" ;;
        --printconfig) printconfig="yes" ;;
        --)
            shift
            break
            ;;
        *)
            PARMS_TO_STORE="${PARMS_TO_STORE:+$PARMS_TO_STORE }$1"
            case "$1" in
                --kver)
                    kernel="$2"
                    PARMS_TO_STORE+=" '$2'"
                    shift
                    ;;
                -a | --add)
                    add_dracutmodules_l+=("$2")
                    PARMS_TO_STORE+=" '$2'"
                    shift
                    ;;
                --force-add)
                    force_add_dracutmodules_l+=("$2")
                    PARMS_TO_STORE+=" '$2'"
                    shift
                    ;;
                --add-drivers)
                    add_drivers_l+=("$2")
                    PARMS_TO_STORE+=" '$2'"
                    shift
                    ;;
                --force-drivers)
                    force_drivers_l+=("$2")
                    PARMS_TO_STORE+=" '$2'"
                    shift
                    ;;
                --omit-drivers)
                    omit_drivers_l+=("$2")
                    PARMS_TO_STORE+=" '$2'"
                    shift
                    ;;
                -m | --modules)
                    dracutmodules_l+=("$2")
                    PARMS_TO_STORE+=" '$2'"
                    shift
                    ;;
                -o | --omit)
                    omit_dracutmodules_l+=("$2")
                    PARMS_TO_STORE+=" '$2'"
                    shift
                    ;;
                --prefer)
                    prefer_dracutmodules_l+=("$2")
                    PARMS_TO_STORE+=" '$2'"
                    shift
                    ;;
                -d | --drivers)
                    drivers_l+=("$2")
                    PARMS_TO_STORE+=" '$2'"
                    shift
                    ;;
                --filesystems)
                    filesystems_l+=("$2")
                    PARMS_TO_STORE+=" '$2'"
                    shift
                    ;;
                -I | --install)
                    install_items_l+=("$2")
                    PARMS_TO_STORE+=" '$2'"
                    shift
                    ;;
                --remove)
                    remove_items_l+=("$2")
                    PARMS_TO_STORE+=" '$2'"
                    shift
                    ;;
                --install-optional)
                    install_optional_items_l+=("$2")
                    PARMS_TO_STORE+=" '$2'"
                    shift
                    ;;
                --fwdir)
                    fw_dir_l+=("$2")
                    PARMS_TO_STORE+=" '$2'"
                    shift
                    ;;
                --libdirs)
                    libdirs_l+=("$2")
                    PARMS_TO_STORE+=" '$2'"
                    shift
                    ;;
                --fscks)
                    fscks_l+=("$2")
                    PARMS_TO_STORE+=" '$2'"
                    shift
                    ;;
                --add-fstab)
                    add_fstab_l+=("$2")
                    PARMS_TO_STORE+=" '$2'"
                    shift
                    ;;
                --mount)
                    fstab_lines+=("$2")
                    PARMS_TO_STORE+=" '$2'"
                    shift
                    ;;
                --add-device | --device)
                    add_device_l+=("$2")
                    PARMS_TO_STORE+=" '$2'"
                    shift
                    ;;
                --kernel-cmdline)
                    kernel_cmdline_l+=("$2")
                    PARMS_TO_STORE+=" '$2'"
                    shift
                    ;;
                --nofscks) nofscks_l="yes" ;;
                --ro-mnt) ro_mnt_l="yes" ;;
                -k | --kmoddir)
                    drivers_dir_l="$2"
                    PARMS_TO_STORE+=" '$2'"
                    shift
                    ;;
                -c | --conf)
                    conffile="$2"
                    PARMS_TO_STORE+=" '$2'"
                    shift
                    ;;
                --confdir)
                    confdir="$2"
                    PARMS_TO_STORE+=" '$2'"
                    shift
                    ;;
                --add-confdir)
                    add_confdir="$2"
                    PARMS_TO_STORE+=" '$2'"
                    shift
                    ;;
                -r | --sysroot)
                    sysroot_l="$2"
                    PARMS_TO_STORE+=" '$2'"
                    shift
                    ;;
                --compress)
                    compress_l="$2"
                    PARMS_TO_STORE+=" '$2'"
                    shift
                    ;;
                --compress-level)
                    compress_level_l="$2"
                    PARMS_TO_STORE+=" '$2'"
                    shift
                    ;;
                --squash-compressor)
                    squash_compress_l="$2"
                    PARMS_TO_STORE+=" '$2'"
                    shift
                    ;;
                --prefix)
                    prefix_l="$2"
                    PARMS_TO_STORE+=" '$2'"
                    shift
                    ;;
                --loginstall)
                    loginstall_l="$2"
                    PARMS_TO_STORE+=" '$2'"
                    shift
                    ;;
                --kernel-only)
                    kernel_only="yes"
                    no_kernel="no"
                    ;;
                --no-kernel)
                    kernel_only="no"
                    no_kernel="yes"
                    ;;
                --print-cmdline)
                    print_cmdline="yes"
                    hostonly_l="yes"
                    kernel_only="yes"
                    no_kernel="yes"
                    ;;
                --early-microcode)
                    early_microcode_l="yes"
                    ;;
                --no-early-microcode)
                    early_microcode_l="no"
                    ;;
                --strip) do_strip_l="yes" ;;
                --aggressive-strip) aggressive_strip_l="yes" ;;
                --nostrip) do_strip_l="no" ;;
                --hardlink) do_hardlink_l="yes" ;;
                --nohardlink) do_hardlink_l="no" ;;
                --noprefix) prefix_l="/" ;;
                --mdadmconf) mdadmconf_l="yes" ;;
                --nomdadmconf) mdadmconf_l="no" ;;
                --lvmconf) lvmconf_l="yes" ;;
                --nolvmconf) lvmconf_l="no" ;;
                --nvmf-nbft-mode)
                    nvmf_nbft_mode_l="$2"
                    PARMS_TO_STORE+=" '$2'"
                    shift
                    ;;
                --profile) profile="yes" ;;
                --sshkey)
                    sshkey="$2"
                    PARMS_TO_STORE+=" '$2'"
                    shift
                    ;;
                -l | --local)
                    allowlocal="yes"
                    if [[ -f "$(readlink -f "${0%/*}")/dracut.sh" ]]; then
                        dracutbasedir="$(readlink -f "${0%/*}")"
                        # dracutbasedir is repository, add to PATH to use built
                        # executables
                        export PATH="${dracutbasedir}:${PATH}"
                    fi
                    ;;
                -H | --hostonly | --host-only)
                    hostonly_l="yes"
                    ;;
                -N | --no-hostonly | --no-host-only)
                    hostonly_l="no"
                    ;;
                --hostonly-mode)
                    hostonly_mode_l="$2"
                    PARMS_TO_STORE+=" '$2'"
                    shift
                    ;;
                --hostonly-cmdline)
                    hostonly_cmdline_l="yes"
                    ;;
                --hostonly-i18n)
                    i18n_install_all_l="no"
                    ;;
                --hostonly-nics)
                    hostonly_nics_l+=("$2")
                    PARMS_TO_STORE+=" '$2'"
                    shift
                    ;;
                --no-hostonly-i18n)
                    i18n_install_all_l="yes"
                    ;;
                --no-hostonly-cmdline)
                    hostonly_cmdline_l="no"
                    ;;
                --no-hostonly-default-device)
                    hostonly_default_device="no"
                    ;;
                --persistent-policy)
                    persistent_policy_l="$2"
                    PARMS_TO_STORE+=" '$2'"
                    shift
                    ;;
                --fstab) use_fstab_l="yes" ;;
                --bzip2) compress_l="bzip2" ;;
                --lzma) compress_l="lzma" ;;
                --xz) compress_l="xz" ;;
                --lzo) compress_l="lzop" ;;
                --lz4) compress_l="lz4" ;;
                --zstd) compress_l="zstd" ;;
                --no-compress) _no_compress_l="cat" ;;
                --gzip) compress_l="gzip" ;;
                --enhanced-cpio) enhanced_cpio_l="yes" ;;
                --list-modules)
                    do_list="yes"
                    kernel_only="no"
                    no_kernel="yes"
                    ;;
                -M | --show-modules)
                    show_modules_l="yes"
                    ;;
                --keep) keep="yes" ;;
                --noimageifnotneeded) noimageifnotneeded="yes" ;;
                --reproducible) reproducible_l="yes" ;;
                --no-reproducible) reproducible_l="no" ;;
                --uefi) uefi_l="yes" ;;
                --ukify) ukify_l="yes" ;;
                --no-uefi) uefi_l="no" ;;
                --no-ukify) ukify_l="no" ;;
                --uefi-stub)
                    uefi_stub_l="$2"
                    PARMS_TO_STORE+=" '$2'"
                    shift
                    ;;
                --uefi-splash-image)
                    uefi_splash_image_l="$2"
                    PARMS_TO_STORE+=" '$2'"
                    shift
                    ;;
                --uefi-signing-provider)
                    uefi_signing_provider_l="$2"
                    PARMS_TO_STORE+=" '$2'"
                    shift
                    ;;
                --uefi-signing-engine)
                    uefi_signing_engine_l="$2"
                    PARMS_TO_STORE+=" '$2'"
                    shift
                    ;;
                --uefi-cert-provider)
                    uefi_cert_provider_l="$2"
                    PARMS_TO_STORE+=" '$2'"
                    shift
                    ;;
                --uefi-secureboot-tool)
                    uefi_secureboot_tool_l="$2"
                    PARMS_TO_STORE+=" '$2'"
                    shift
                    ;;
                --uefi-secureboot-cert)
                    uefi_secureboot_cert_l="$2"
                    PARMS_TO_STORE+=" '$2'"
                    shift
                    ;;
                --uefi-secureboot-key)
                    uefi_secureboot_key_l="$2"
                    PARMS_TO_STORE+=" '$2'"
                    shift
                    ;;
                --uefi-secureboot-cert-name)
                    uefi_secureboot_cert_name_l="$2"
                    PARMS_TO_STORE+=" '$2'"
                    shift
                    ;;
                --uefi-secureboot-cert-dir)
                    uefi_secureboot_cert_dir_l="$2"
                    PARMS_TO_STORE+=" '$2'"
                    shift
                    ;;
                --uefi-pcr-private-key)
                    uefi_pcr_private_keys_l+=("$2")
                    PARMS_TO_STORE+=" '$2'"
                    shift
                    ;;
                --uefi-pcr-public-key)
                    uefi_pcr_public_keys_l+=("$2")
                    PARMS_TO_STORE+=" '$2'"
                    shift
                    ;;
                --uefi-pcr-cert)
                    uefi_pcr_certs_l+=("$2")
                    PARMS_TO_STORE+=" '$2'"
                    shift
                    ;;
                --uefi-pcr-phases)
                    uefi_pcr_policies_l+=("$2")
                    PARMS_TO_STORE+=" '$2'"
                    shift
                    ;;
                --uefi-pcr-policyref)
                    uefi_pcr_policyrefs_l+=("$2")
                    PARMS_TO_STORE+=" '$2'"
                    shift
                    ;;
                --uefi-pcr-banks)
                    uefi_pcr_banks_l="$2"
                    PARMS_TO_STORE+=" '$2'"
                    shift
                    ;;
                --uefi-pcr-initrd-policy) uefi_pcr_initrd_policy_l="yes" ;;
                --no-uefi-pcr-initrd-policy) uefi_pcr_initrd_policy_l="no" ;;
                --kernel-image)
                    kernel_image_l="$2"
                    PARMS_TO_STORE+=" '$2'"
                    shift
                    ;;
                --sbat)
                    sbat_l="$2"
                    PARMS_TO_STORE+=" '$2'"
                    shift
                    ;;
                --no-machineid)
                    machine_id_l="no"
                    ;;
                *) # should not even reach this point
                    printf "\n!Unknown option: '%s'\n\n" "$1" >&2
                    usage
                    exit 1
                    ;;
            esac
            ;;
    esac
    shift
done

# getopt cannot handle multiple arguments, so just handle "-I,--include"
# the old fashioned way

while (($# > 0)); do
    if [ "${1%%=*}" == "++include" ]; then
        include_src+=("$2")
        include_target+=("$3")
        PARMS_TO_STORE="${PARMS_TO_STORE:+$PARMS_TO_STORE }--include '$2' '$3'"
        shift 2
    fi
    shift
done

[[ $sysroot_l ]] && dracutsysrootdir="$sysroot_l"

export LC_ALL=C
export LANG=C
unset LC_MESSAGES
unset LC_CTYPE
unset GREP_OPTIONS

export DRACUT_LOG_LEVEL=warning
[[ $debug ]] && {
    export DRACUT_LOG_LEVEL=debug
    export PS4='${BASH_SOURCE}@${LINENO}(${FUNCNAME[0]-}): '
    set -x
}

[[ $profile ]] && {
    export PS4='+ $(date "+%s.%N") ${BASH_SOURCE}@${LINENO}: '
    set -x
    debug=yes
}

[[ ${dracutbasedir-} ]] || dracutbasedir="$(realpath "${BASH_SOURCE[0]%/*}/../lib/dracut")"
if [[ ! -d $dracutbasedir ]]; then
    printf "dracut[F]: base directory '%s' does not exist.\n" "$dracutbasedir" >&2
    exit 1
fi

export DRACUT_ARCH=${DRACUT_ARCH:-$(uname -m)}

# These config variables needs to be exported for dracut-install.
export add_dlopen_features="" omit_dlopen_features=""

if ! [[ $kernel ]] && [[ $regenerate_all_l != "yes" ]]; then
    if [[ -z ${dracutsysrootdir-} ]] \
        && type -P systemd-detect-virt &> /dev/null && ! systemd-detect-virt -c &> /dev/null && ! systemd-detect-virt -r &> /dev/null; then
        kernel="$(uname -r)"
    else
        # shellcheck disable=SC2012
        kernel="$(cd "${dracutsysrootdir-}"/lib/modules && ls -1v | tail -1)"
    fi
fi

# if we were not passed a config file, try the default one
if [[ -z $conffile ]]; then
    if [[ $allowlocal ]]; then
        conffile="$dracutbasedir/dracut.conf"
    else
        conffile="${dracutsysrootdir-}/etc/dracut.conf"
    fi
elif [[ ! -e $conffile ]]; then
    printf "%s\n" "dracut[F]: Configuration file '$conffile' not found." >&2
    exit 1
fi

if [[ -z $confdir ]]; then
    if [[ $allowlocal ]]; then
        confdir="$dracutbasedir/dracut.conf.d"
    else
        confdir="${dracutsysrootdir-}/etc/dracut.conf.d"
    fi
elif [[ ! -d $confdir ]]; then
    printf "%s\n" "dracut[F]: Configuration directory '$confdir' not found." >&2
    exit 1
fi

if [[ -n $add_confdir ]]; then
    if [[ -d $add_confdir ]]; then
        :
    # Check if it exists under $confdir.
    elif [[ -d $confdir/$add_confdir ]]; then
        add_confdir="$confdir/$add_confdir"
    elif [[ -d $dracutbasedir/dracut.conf.d/$add_confdir ]]; then
        add_confdir="$dracutbasedir/dracut.conf.d/$add_confdir"
    else
        printf "%s\n" "dracut[F]: Configuration directory '$add_confdir' not found." >&2
        exit 1
    fi
fi

# source our config file
if [[ -f $conffile ]]; then
    check_conf_file "$conffile"
    # shellcheck disable=SC1090
    . "$conffile"
fi

# source our config dir
for f in $(dropindirs_sort ".conf" "$confdir" ${add_confdir:+"$add_confdir"} "$dracutbasedir/dracut.conf.d" "/run/initramfs/dracut.conf.d"); do
    check_conf_file "$f"
    # shellcheck disable=SC1090
    [[ -e $f ]] && . "$f"
done

# regenerate_all shouldn't be set in conf files
regenerate_all=$regenerate_all_l
if [[ $parallel_l == "yes" ]]; then
    parallel=yes
fi

if [[ $regenerate_all == "yes" ]]; then
    ret=0
    if [[ $kernel ]]; then
        printf "%s\n" "dracut[F]: --regenerate-all cannot be called with a kernel version." >&2
        exit 1
    fi

    if [[ $outfile ]]; then
        printf "%s\n" "dracut[F]: --regenerate-all cannot be called with an image file." >&2
        exit 1
    fi

    ((len = ${#dracut_args[@]}))
    for ((i = 0; i < len; i++)); do
        case ${dracut_args[$i]} in
            --regenerate-all | --parallel)
                # shellcheck disable=SC2184
                unset dracut_args["$i"]
                ;;
        esac
    done

    cd "${dracutsysrootdir-}"/lib/modules || exit 1
    if [[ $parallel != "yes" ]]; then
        for i in *; do
            [[ -f $i/modules.dep ]] || [[ -f $i/modules.dep.bin ]] || continue
            "$dracut_cmd" --kver="$i" "${dracut_args[@]}"
            _rc=$?
            if [[ $_rc -gt 0 ]]; then
                printf "%s\n" "dracut[F]: image generation failed for kernel '$i'." >&2
                ((ret += _rc))
            fi
        done
    else
        for i in *; do
            [[ -f $i/modules.dep ]] || [[ -f $i/modules.dep.bin ]] || continue
            "$dracut_cmd" --kver="$i" "${dracut_args[@]}" &
        done
        while :; do
            wait -n
            wst=$?
            if [[ $wst == 127 ]]; then
                break
            else
                ((ret += wst))
            fi
        done

        if [[ $ret -gt 0 ]]; then
            printf "%s\n" "dracut[F]: image generation failed." >&2
        fi
    fi
    exit "$ret"
fi

# Ensure that the standard search paths are searched.
for path in /usr/sbin /usr/bin /sbin /bin; do
    if ! [[ ":${PATH}:" =~ .*:${path}:.* ]]; then
        PATH="${PATH:+${PATH}:}$path"
    fi
done

export SYSTEMCTL=${SYSTEMCTL:-systemctl}

# these options need to be converted in to arrays from the config file for simultaneous index access
# shellcheck disable=SC2162
[[ $uefi_pcr_private_keys ]] && read -a uefi_pcr_private_keys <<< "${uefi_pcr_private_keys}"
# shellcheck disable=SC2162
[[ $uefi_pcr_public_keys ]] && read -a uefi_pcr_public_keys <<< "${uefi_pcr_public_keys}"
# shellcheck disable=SC2162
[[ $uefi_pcr_certs ]] && read -a uefi_pcr_certs <<< "${uefi_pcr_certs}"
# shellcheck disable=SC2162
[[ $uefi_pcr_policies ]] && read -a uefi_pcr_policies <<< "${uefi_pcr_policies}"
# shellcheck disable=SC2162
[[ $uefi_pcr_policyrefs ]] && read -a uefi_pcr_policyrefs <<< "${uefi_pcr_policyrefs}" \
    && uefi_pcr_policyrefs=("${uefi_pcr_policyrefs[@]#name:}")

# these options add to the stuff in the config file
((${#add_dracutmodules_l[@]})) && add_dracutmodules+=" ${add_dracutmodules_l[*]} "
((${#omit_dracutmodules_l[@]})) && omit_dracutmodules+=" ${omit_dracutmodules_l[*]} "
((${#force_add_dracutmodules_l[@]})) && force_add_dracutmodules+=" ${force_add_dracutmodules_l[*]} "
((${#prefer_dracutmodules_l[@]})) && prefer_dracutmodules+=" ${prefer_dracutmodules_l[*]} "
((${#fscks_l[@]})) && fscks+=" ${fscks_l[*]} "
((${#add_fstab_l[@]})) && add_fstab+=" ${add_fstab_l[*]} "
((${#install_items_l[@]})) && install_items+=" ${install_items_l[*]} "
((${#remove_items_l[@]})) && remove_items+=" ${remove_items_l[*]} "
((${#install_optional_items_l[@]})) && install_optional_items+=" ${install_optional_items_l[*]} "
((${#hostonly_nics_l[@]})) && hostonly_nics+=" ${hostonly_nics_l[*]} "
((${#uefi_pcr_private_keys_l[@]})) && uefi_pcr_private_keys+=("${uefi_pcr_private_keys_l[@]}")
# shellcheck disable=SC2207
((${#uefi_pcr_public_keys_l[@]})) && uefi_pcr_public_keys+=($(path_rel_to_abs "${uefi_pcr_public_keys_l[@]}"))
((${#uefi_pcr_certs_l[@]})) && uefi_pcr_certs+=("${uefi_pcr_certs_l[@]}")
((${#uefi_pcr_policies_l[@]})) && uefi_pcr_policies+=("${uefi_pcr_policies_l[@]}")
((${#uefi_pcr_policyrefs_l[@]})) && uefi_pcr_policyrefs+=("${uefi_pcr_policyrefs_l[@]}")

# these options override the stuff in the config file
((${#dracutmodules_l[@]})) && dracutmodules="${dracutmodules_l[*]}"
((${#filesystems_l[@]})) && filesystems="${filesystems_l[*]}"
((${#fw_dir_l[@]})) && fw_dir="${fw_dir_l[*]}"
((${#libdirs_l[@]})) && libdirs="${libdirs_l[*]}"

[[ $stdloglvl_l ]] && stdloglvl=$stdloglvl_l
[[ ! ${stdloglvl-} ]] && stdloglvl=3
stdloglvl=$((stdloglvl + verbosity_mod_l))
((stdloglvl > 6)) && stdloglvl=6
((stdloglvl < 0)) && stdloglvl=0

[[ $drivers_dir_l ]] && drivers_dir=$drivers_dir_l
drivers_dir="${drivers_dir%"${drivers_dir##*[!/]}"}"
[[ $do_strip_l ]] && do_strip=$do_strip_l
[[ $do_strip ]] || do_strip=yes
[[ $aggressive_strip_l ]] && aggressive_strip=$aggressive_strip_l
[[ $do_hardlink_l ]] && do_hardlink=$do_hardlink_l
[[ $do_hardlink ]] || do_hardlink=yes
[[ $prefix_l ]] && prefix=$prefix_l
[[ $prefix == "/" ]] && unset prefix
[[ $hostonly_l ]] && hostonly=$hostonly_l
[[ $hostonly_cmdline_l ]] && hostonly_cmdline=$hostonly_cmdline_l
[[ $hostonly_mode_l ]] && hostonly_mode=$hostonly_mode_l
# shellcheck disable=SC2034
[[ $i18n_install_all_l ]] && i18n_install_all=$i18n_install_all_l
# shellcheck disable=SC2034
[[ $persistent_policy_l ]] && persistent_policy=$persistent_policy_l
[[ $use_fstab_l ]] && use_fstab=$use_fstab_l
[[ $mdadmconf_l ]] && mdadmconf=$mdadmconf_l
[[ $lvmconf_l ]] && lvmconf=$lvmconf_l
[[ $fw_dir ]] || {
    [[ -e /sys/module/firmware_class/parameters/path ]] \
        && fw_path_para=$(< /sys/module/firmware_class/parameters/path)
    fw_dir="${fw_path_para:+${dracutsysrootdir-}$fw_path_para:}${dracutsysrootdir-}/lib/firmware/updates/$kernel:${dracutsysrootdir-}/lib/firmware/updates:${dracutsysrootdir-}/lib/firmware/$kernel:${dracutsysrootdir-}/lib/firmware"
}
[[ $tmpdir_l ]] && tmpdir="$tmpdir_l"
[[ $tmpdir ]] || tmpdir="$TMPDIR"
[[ $tmpdir ]] || tmpdir="${dracutsysrootdir-}"/var/tmp
[[ $INITRD_COMPRESS ]] && compress=$INITRD_COMPRESS
[[ $compress_l ]] && compress=$compress_l
[[ $compress_level_l ]] && {
    compress_level_bzip2=$compress_level_l
    compress_level_gzip=$compress_level_l
    compress_level_lz4=$compress_level_l
    compress_level_lzma=$compress_level_l
    compress_level_lzop=$compress_level_l
    compress_level_xz=$compress_level_l
    compress_level_zstd=$compress_level_l
}
[[ $squash_compress_l ]] && squash_compress=$squash_compress_l
[[ $enhanced_cpio_l ]] && enhanced_cpio=$enhanced_cpio_l
[[ $show_modules_l ]] && show_modules=$show_modules_l
[[ $nofscks_l ]] && nofscks="yes"
[[ $ro_mnt_l ]] && ro_mnt="yes"
[[ $early_microcode_l ]] && early_microcode=$early_microcode_l
[[ $early_microcode ]] || early_microcode=yes
[[ $early_microcode_image_dir ]] || early_microcode_image_dir=("${dracutsysrootdir-}"/boot)
[[ $early_microcode_image_name ]] \
    || early_microcode_image_name=('intel-uc.img' 'intel-ucode.img' 'amd-uc.img' 'amd-ucode.img' 'early_ucode.cpio' 'microcode.cpio')
[[ $logfile_l ]] && logfile="$logfile_l"
[[ $reproducible_l ]] && reproducible="$reproducible_l"
[[ $loginstall_l ]] && loginstall="$loginstall_l"
[[ $uefi_l ]] && uefi=$uefi_l
[[ $ukify_l ]] && ukify=$ukify_l
[[ $uefi_stub_l ]] && uefi_stub=$(path_rel_to_abs "$uefi_stub_l")
[[ $uefi_splash_image_l ]] && uefi_splash_image=$(path_rel_to_abs "$uefi_splash_image_l")
[[ $uefi_signing_provider_l ]] && uefi_signing_provider="$uefi_signing_provider_l"
[[ $uefi_signing_engine_l ]] && uefi_signing_engine="$uefi_signing_engine_l"
[[ $uefi_cert_provider_l ]] && uefi_cert_provider="$uefi_cert_provider_l"
[[ $uefi_secureboot_tool_l ]] && uefi_secureboot_tool="$uefi_secureboot_tool_l"
[[ $uefi_secureboot_cert_l ]] && uefi_secureboot_cert="$uefi_secureboot_cert_l"
[[ $uefi_secureboot_key_l ]] && uefi_secureboot_key="$uefi_secureboot_key_l"
[[ $uefi_secureboot_cert_name_l ]] && uefi_secureboot_cert_name="$uefi_secureboot_cert_name_l"
[[ $uefi_secureboot_cert_dir_l ]] && uefi_secureboot_cert_dir=$(path_rel_to_abs "$uefi_secureboot_cert_dir_l")
[[ $uefi_pcr_banks_l ]] && uefi_pcr_banks="$uefi_pcr_banks_l"
[[ $uefi_pcr_initrd_policy_l ]] && uefi_pcr_initrd_policy="$uefi_pcr_initrd_policy_l"
[[ $kernel_image_l ]] && kernel_image=$(path_rel_to_abs "$kernel_image_l")
[[ $sbat_l ]] && sbat="$sbat_l"
[[ $machine_id_l ]] && machine_id="$machine_id_l"
[[ $nvmf_nbft_mode_l ]] && nvmf_nbft_mode=$nvmf_nbft_mode_l

TMPDIR="$(realpath -e "$tmpdir")"
readonly TMPDIR
[ -d "$TMPDIR" ] || {
    printf "%s\n" "dracut[F]: Invalid tmpdir '$tmpdir'." >&2
    exit 1
}

DRACUT_TMPDIR="$(mktemp -p "$TMPDIR/" -d -t dracut.dXXXXXX)"
readonly DRACUT_TMPDIR
[ -d "$DRACUT_TMPDIR" ] || {
    printf "%s\n" "dracut[F]: mktemp -p '$TMPDIR/' -d -t dracut.dXXXXXX failed." >&2
    exit 1
}

# shellcheck source=./dracut-functions.sh
. "$dracutbasedir"/dracut-functions.sh

if ! [[ $outfile ]]; then
    if [[ $machine_id != "no" ]]; then
        if [[ -d "${dracutsysrootdir-}"/efi/Default ]] \
            || [[ -d "${dracutsysrootdir-}"/boot/Default ]] \
            || [[ -d "${dracutsysrootdir-}"/boot/efi/Default ]]; then
            MACHINE_ID="Default"
        elif [[ -s "${dracutsysrootdir-}"/etc/machine-id ]]; then
            read -r MACHINE_ID < "${dracutsysrootdir-}"/etc/machine-id
            [[ $MACHINE_ID == "uninitialized" ]] && MACHINE_ID="Default"
        else
            MACHINE_ID="Default"
        fi
    fi

    if [[ $uefi == "yes" ]]; then
        BUILD_ID=$(cat "${dracutsysrootdir-}"/etc/os-release "${dracutsysrootdir-}"/usr/lib/os-release \
            | while read -r line || [[ $line ]]; do
                [[ $line =~ BUILD_ID\=* ]] && eval "$line" && echo "$BUILD_ID" && break
            done)
        if [[ -z ${dracutsysrootdir-} ]]; then
            if [[ -d /efi ]] && mountpoint -q /efi; then
                efidir=/efi/EFI
            else
                efidir=/boot/EFI
                if [[ -d /boot/efi/EFI ]]; then
                    efidir=/boot/efi/EFI
                fi
            fi
        else
            efidir=/boot/EFI
            if [[ -d ${dracutsysrootdir-}/boot/efi/EFI ]]; then
                efidir=/boot/efi/EFI
            fi
        fi
        mkdir -p "${dracutsysrootdir-}$efidir/Linux"
        outfile="${dracutsysrootdir-}$efidir/Linux/linux-$kernel${MACHINE_ID:+-${MACHINE_ID}}${BUILD_ID:+-${BUILD_ID}}.efi"
    else
        if ! [[ $initrdname ]]; then
            initrdname="initramfs-${kernel}.img"
        fi
        if [[ -d "${dracutsysrootdir-}"/efi/loader/entries || -L "${dracutsysrootdir-}"/efi/loader/entries ]] \
            && [[ $MACHINE_ID ]] \
            && [[ -d "${dracutsysrootdir-}"/efi/${MACHINE_ID} || -L "${dracutsysrootdir-}"/efi/${MACHINE_ID} ]]; then
            outfile="${dracutsysrootdir-}/efi/${MACHINE_ID}/${kernel}/initrd"
        elif [[ -d "${dracutsysrootdir-}"/boot/loader/entries || -L "${dracutsysrootdir-}"/boot/loader/entries ]] \
            && [[ $MACHINE_ID ]] \
            && [[ -d "${dracutsysrootdir-}"/boot/${MACHINE_ID} || -L "${dracutsysrootdir-}"/boot/${MACHINE_ID} ]]; then
            outfile="${dracutsysrootdir-}/boot/${MACHINE_ID}/${kernel}/initrd"
        elif [[ -d "${dracutsysrootdir-}"/boot/efi/loader/entries || -L "${dracutsysrootdir-}"/boot/efi/loader/entries ]] \
            && [[ $MACHINE_ID ]] \
            && [[ -d "${dracutsysrootdir-}"/boot/efi/${MACHINE_ID} || -L "${dracutsysrootdir-}"/boot/efi/${MACHINE_ID} ]]; then
            outfile="${dracutsysrootdir-}/boot/efi/${MACHINE_ID}/${kernel}/initrd"
        elif [[ -f "${dracutsysrootdir-}"/lib/modules/${kernel}/initrd ]]; then
            outfile="${dracutsysrootdir-}/lib/modules/${kernel}/initrd"
        elif [[ -e ${dracutsysrootdir-}/boot/vmlinuz-${kernel} ||
            -e ${dracutsysrootdir-}/boot/vmlinux-${kernel} ||
            -e ${dracutsysrootdir-}/boot/kernel-${kernel} ]]; then
            outfile="${dracutsysrootdir-}/boot/$initrdname"
        elif [[ -z ${dracutsysrootdir-} ]] \
            && [[ $MACHINE_ID ]] \
            && mountpoint -q /efi; then
            outfile="/efi/${MACHINE_ID}/${kernel}/initrd"
        elif [[ -z ${dracutsysrootdir-} ]] \
            && [[ $MACHINE_ID ]] \
            && mountpoint -q /boot/efi; then
            outfile="/boot/efi/${MACHINE_ID}/${kernel}/initrd"
        else
            outfile="${dracutsysrootdir-}/boot/$initrdname"
        fi
    fi
fi

# eliminate IFS hackery when messing with fw_dir
export DRACUT_FIRMWARE_PATH=${fw_dir// /:}
fw_dir=${fw_dir//:/ }

# check for logfile and try to create one if it doesn't exist
if [[ -n $logfile ]]; then
    if [[ ! -f $logfile ]]; then
        if ! touch "$logfile"; then
            dwarn "touch $logfile failed."
        fi
    fi
fi

# handle compression options.
DRACUT_COMPRESS_BZIP2=${DRACUT_COMPRESS_BZIP2:-bzip2}
DRACUT_COMPRESS_LBZIP2=${DRACUT_COMPRESS_LBZIP2:-lbzip2}
DRACUT_COMPRESS_LZMA=${DRACUT_COMPRESS_LZMA:-lzma}
DRACUT_COMPRESS_XZ=${DRACUT_COMPRESS_XZ:-xz}
DRACUT_COMPRESS_GZIP=${DRACUT_COMPRESS_GZIP:-gzip}
DRACUT_COMPRESS_PIGZ=${DRACUT_COMPRESS_PIGZ:-pigz}
DRACUT_COMPRESS_LZOP=${DRACUT_COMPRESS_LZOP:-lzop}
DRACUT_COMPRESS_ZSTD=${DRACUT_COMPRESS_ZSTD:-zstd}
DRACUT_COMPRESS_LZ4=${DRACUT_COMPRESS_LZ4:-lz4}
DRACUT_COMPRESS_CAT=${DRACUT_COMPRESS_CAT:-cat}

if [[ $_no_compress_l == "$DRACUT_COMPRESS_CAT" ]]; then
    compress="$DRACUT_COMPRESS_CAT"
fi

check_kernel_compress_support() {
    local kern_compress_config
    case $1 in
        "$DRACUT_COMPRESS_LBZIP2" | "$DRACUT_COMPRESS_BZIP2" | lbzip2 | bzip2 | */lbzip2 | */bzip2)
            kern_compress_config=CONFIG_RD_BZIP2
            ;;
        "$DRACUT_COMPRESS_LZMA" | lzma | */lzma)
            kern_compress_config=CONFIG_RD_LZMA
            ;;
        "$DRACUT_COMPRESS_XZ" | xz | */xz)
            kern_compress_config=CONFIG_RD_XZ
            ;;
        "$DRACUT_COMPRESS_PIGZ" | "$DRACUT_COMPRESS_GZIP" | pigz | gzip | */pigz | */gzip)
            kern_compress_config=CONFIG_RD_GZIP
            ;;
        "$DRACUT_COMPRESS_LZOP" | lzop | */lzop)
            kern_compress_config=CONFIG_RD_LZO
            ;;
        "$DRACUT_COMPRESS_ZSTD" | zstd | */zstd)
            kern_compress_config=CONFIG_RD_ZSTD
            ;;
        "$DRACUT_COMPRESS_LZ4" | lz4 | */lz4)
            kern_compress_config=CONFIG_RD_LZ4
            ;;
        "$DRACUT_COMPRESS_CAT" | cat | */cat)
            return 0
            ;;
        *)
            derror "unknown kernel config option for compressor $1"
            return 0
            ;;
    esac

    check_kernel_config $kern_compress_config
    return $?
}

# Returns 0 if the process runs in a chroot. Otherwise returns 1.
# Return 2 in case /proc is not mounted or /proc/1/root cannot be accessed.
is_chroot() {
    local pid1root_stat
    pid1root_stat=$(stat -Lc "%d/%i" /proc/1/root 2> /dev/null) || return 2
    [ "$(stat -c "%d/%i" /)" != "$pid1root_stat" ]
}

# hostonly shell variable defaults to "-h" if not specified
if [[ ${hostonly-} == "no" ]]; then
    unset hostonly
else
    hostonly="-h"
fi

if [[ ${hostonly-} ]]; then
    if ! findmnt --target "/dev" &> /dev/null; then
        dwarning "Turning off host-only mode: /dev is not mounted!"
        unset hostonly
    elif ! findmnt --target "/sys" &> /dev/null; then
        dwarning "Hostonly mode with no /sys mounted!"
    fi
fi

if [[ ${hostonly-} ]] && ! [[ $hostonly_cmdline ]] && ! is_chroot; then
    # Enable hostonly-cmdline by default in hostonly mode (unless in chroot)
    hostonly_cmdline="yes"
fi

if type -P systemd-detect-virt &> /dev/null && container=$(systemd-detect-virt -c) &> /dev/null; then
    export DRACUT_NO_MKNOD=1
    dinfo "Detected $container container."

    if [[ ${hostonly-} ]] && ! [[ $hostonly_cmdline ]]; then
        # Disable hostonly-cmdline by default in hostonly mode when container detected
        hostonly_cmdline="no"
    fi
fi

case $hostonly_mode in
    '')
        [[ ${hostonly-} ]] && hostonly_mode="sloppy"
        ;;
    sloppy | strict)
        if [[ ! ${hostonly-} ]]; then
            unset hostonly_mode
        fi
        ;;
    *)
        dfatal "Invalid hostonly mode '$hostonly_mode'."
        exit 1
        ;;
esac

# make sure these variables are never unset
hostonly=${hostonly-}
hostonly_mode=${hostonly_mode-}

if [[ $reproducible == yes ]] && [[ -z ${SOURCE_DATE_EPOCH-} ]]; then
    SOURCE_DATE_EPOCH=$(stat -c %Y "$dracutbasedir/dracut-functions.sh")
    export SOURCE_DATE_EPOCH
fi

if [[ -z $DRACUT_KMODDIR_OVERRIDE && -n $drivers_dir ]]; then
    drivers_basename="${drivers_dir##*/}"
    if [[ -n $drivers_basename && $drivers_basename != "$kernel" ]]; then
        dfatal "The provided directory where to look for kernel modules ($drivers_basename)"
        dfatal "does not match the kernel version set for the initramfs ($kernel)."
        dfatal "Set DRACUT_KMODDIR_OVERRIDE=1 to ignore this check."
        exit 1
    fi
    drivers_dirname="${drivers_dir%/*}/"
    if [[ ! $drivers_dirname =~ .*/lib/modules/$ ]]; then
        dfatal "drivers_dir path ${drivers_dir_l:+"set via -k/--kmoddir "}must contain \"/lib/modules/\" as a parent of your kernel module directory,"
        dfatal "or modules may not be placed in the correct location inside the initramfs."
        dfatal "was given: ${drivers_dir}"
        dfatal "expected: ${drivers_dirname}lib/modules/${kernel}"
        dfatal "Please move your modules into the correct directory structure and pass the new location,"
        dfatal "or set DRACUT_KMODDIR_OVERRIDE=1 to ignore this check."
        exit 1
    fi
fi

if findmnt --raw -n --target "$tmpdir" --output=options | grep -q noexec; then
    [[ $debug == yes ]] && ddebug "Tmpdir '$tmpdir' is mounted with 'noexec'."
    noexec=1
fi

# Cache file used to optimize get_maj_min()
declare -x -r get_maj_min_cache_file="${DRACUT_TMPDIR}/majmin_cache"
: > "$get_maj_min_cache_file"

# clean up after ourselves no matter how we die.
trap '
    ret=$?;
    [[ $keep ]] && echo "Not removing $DRACUT_TMPDIR." >&2 || { [[ $DRACUT_TMPDIR ]] && rm -rf -- "$DRACUT_TMPDIR"; };
    if [[ ${FSFROZEN} ]]; then
      fsfreeze -u "${FSFROZEN}"
    fi
    exit $ret;
    ' EXIT

# clean up after ourselves no matter how we die.
trap 'exit 1;' SIGINT

readonly initdir="${DRACUT_TMPDIR}/initramfs"
readonly squashdir="$initdir/squash_root"
readonly manifest="${DRACUT_TMPDIR}/manifest"
mkdir -p "$initdir"

if [[ $early_microcode == yes ]] || { [[ $acpi_override == yes ]] && [[ -d $acpi_table_dir ]]; }; then
    readonly early_cpio_dir="${DRACUT_TMPDIR}/earlycpio"
    mkdir "$early_cpio_dir"
fi

[[ "${dracutsysrootdir-}" ]] || [[ "$noexec" ]] || export DRACUT_RESOLVE_LAZY="1"

if [[ $print_cmdline ]]; then
    stdloglvl=0
    sysloglvl=0
    fileloglvl=0
    kmsgloglvl=0
fi

export LC_MESSAGES=C kernel

if [[ ${drivers_dir-} ]]; then
    srcmods="$drivers_dir"
else
    srcmods="$(realpath -e "${dracutsysrootdir-}/lib/modules/$kernel")"
fi
export srcmods

# export standard hookdirs
[[ ${hookdirs-} ]] || {
    hookdirs="cmdline pre-udev pre-trigger netroot "
    hookdirs+="initqueue initqueue/settled initqueue/online initqueue/finished initqueue/timeout "
    hookdirs+="pre-mount pre-pivot cleanup mount "
    hookdirs+="emergency shutdown-emergency pre-shutdown shutdown "
    export hookdirs
}

PKG_CONFIG=${PKG_CONFIG:-pkg-config}

dracut_module_included() {
    [[ " $mods_to_load $modules_loaded " == *\ $*\ * ]]
}

dracut_module_path() {
    local _dir

    # shellcheck disable=SC2231
    for _dir in "${dracutbasedir}"/modules.d/??${1}; do
        echo "$_dir"
        return 0
    done
    return 1
}

if [[ ${hostonly-} == "-h" ]] && [[ $no_kernel != yes ]]; then
    if ! [[ $DRACUT_KERNEL_MODALIASES ]] || ! [[ -f $DRACUT_KERNEL_MODALIASES ]]; then
        export DRACUT_KERNEL_MODALIASES="${DRACUT_TMPDIR}/modaliases"
        $DRACUT_INSTALL ${dracutsysrootdir:+-r "$dracutsysrootdir"} ${srcmods:+--kerneldir "$srcmods"} --modalias > "$DRACUT_KERNEL_MODALIASES"
    fi
fi

inst_symlink() {
    local _ret _hostonly_install _resolve_deps
    if [[ $1 == "-H" ]] && [[ $hostonly ]]; then
        _hostonly_install="-H"
        shift
    fi
    [[ -e ${initdir}/"${2:-$1}" ]] && return 0 # already there
    [[ -L ${dracutsysrootdir-}$1 ]] || return 1
    [[ ${DRACUT_RESOLVE_LAZY-} ]] || _resolve_deps=1
    if $DRACUT_INSTALL ${dracutsysrootdir:+-r "$dracutsysrootdir"} ${initdir:+-D "$initdir"} ${loginstall:+-L "$loginstall"} ${_resolve_deps:+-l} ${DRACUT_FIPS_MODE:+-f} ${_hostonly_install:+-H} "$@"; then
        return 0
    else
        _ret=$?
        derror FAILED: "$DRACUT_INSTALL" ${dracutsysrootdir:+-r "$dracutsysrootdir"} ${initdir:+-D "$initdir"} ${loginstall:+-L "$loginstall"} ${_resolve_deps:+-l} ${DRACUT_FIPS_MODE:+-f} ${_hostonly_install:+-H} "$@"
        return $_ret
    fi
}

# shellcheck disable=SC2317,SC2329
dracut_install() {
    inst_multiple "$@"
}

# shellcheck disable=SC2317,SC2329
dracut_instmods() {
    local _ret _silent=0
    local i
    [[ $no_kernel == yes ]] && return
    for i in "$@"; do
        if [[ $i == "--silent" ]]; then
            _silent=1
            break
        fi
    done

    if $DRACUT_INSTALL \
        ${dracutsysrootdir:+-r "$dracutsysrootdir"} \
        ${initdir:+-D "$initdir"} ${loginstall:+-L "$loginstall"} ${hostonly:+-H} ${omit_drivers:+-N "$omit_drivers"} ${srcmods:+--kerneldir "$srcmods"} -m "$@"; then
        return 0
    else
        _ret=$?
        if ((_silent == 0)); then
            derror FAILED: "$DRACUT_INSTALL" ${dracutsysrootdir:+-r "$dracutsysrootdir"} ${initdir:+-D "$initdir"} ${loginstall:+-L "$loginstall"} ${hostonly:+-H} ${omit_drivers:+-N "$omit_drivers"} ${srcmods:+--kerneldir "$srcmods"} -m "$@"
        fi
        return "$_ret"
    fi
}

# this is not used within dracut itself, but external modules use it,
# do not remove it!
# shellcheck disable=SC2317,SC2329
inst_library() {
    inst "$@"
}

# empty function for compatibility
# shellcheck disable=SC2317,SC2329
inst_fsck_help() {
    :
}

# shellcheck disable=SC2317,SC2329
mark_hostonly() {
    for i in "$@"; do
        printf "%s\n" "$i" >> "$initdir/lib/dracut/hostonly-files"
    done
}

# make sure that library links are correct and up to date
build_ld_cache() {
    local dstdir="${dstdir:-"$initdir"}"

    for f in "${dracutsysrootdir-}"/etc/ld.so.conf "${dracutsysrootdir-}"/etc/ld.so.conf.d/*; do
        [[ -f $f ]] && inst_simple "${f}"
    done
    if ! $DRACUT_LDCONFIG -r "$dstdir" -f /etc/ld.so.conf; then
        if [[ $EUID == 0 ]]; then
            derror "ldconfig exited ungracefully"
        else
            derror "ldconfig might need uid=0 (root) for chroot()"
        fi
    fi
}

module_functions=(
    check
    depends
    cmdline
    config
    install
    installkernel
)

# module_check <dracut module> [<forced>] [<module path>]
# execute the check() function of module-setup.sh of <dracut module>
# "check $hostonly" is called
# shellcheck disable=SC2317,SC2329
module_check() {
    local _moddir=$3
    local _ret
    local _forced=0
    local _hostonly=${hostonly-}
    [[ -z $_moddir ]] && _moddir=$(dracut_module_path "$1")
    [ $# -ge 2 ] && _forced=$2
    [[ -f $_moddir/module-setup.sh ]] || return 1
    unset "${module_functions[@]}"
    check() { :; }
    # shellcheck disable=SC1090
    . "$_moddir"/module-setup.sh
    _is_func check || return 0
    [[ $_forced != 0 ]] && unset hostonly
    # don't quote $hostonly to leave argument empty
    # shellcheck disable=SC2086
    moddir="$_moddir" check ${hostonly-}
    _ret=$?
    unset "${module_functions[@]}"
    hostonly=$_hostonly
    return "$_ret"
}

# module_check_mount <dracut module> [<module path>]
# execute the check() function of module-setup.sh of <dracut module>
# "mount_needs=1 check 0" is called
# shellcheck disable=SC2317,SC2329
module_check_mount() {
    local _moddir=$2
    local _ret
    export mount_needs=1
    [[ -z $_moddir ]] && _moddir=$(dracut_module_path "$1")
    [[ -f $_moddir/module-setup.sh ]] || return 1
    unset "${module_functions[@]}"
    check() { false; }
    # shellcheck disable=SC1090
    . "$_moddir"/module-setup.sh
    moddir=$_moddir check 0
    _ret=$?
    unset "${module_functions[@]}"
    unset mount_needs
    return "$_ret"
}

# module_depends <dracut module> [<module path>]
# execute the depends() function of module-setup.sh of <dracut module>
# shellcheck disable=SC2317,SC2329
module_depends() {
    local _moddir=$2
    local _ret
    [[ -z $_moddir ]] && _moddir=$(dracut_module_path "$1")
    [[ -f $_moddir/module-setup.sh ]] || return 1
    unset "${module_functions[@]}"
    depends() { :; }
    # shellcheck disable=SC1090
    . "$_moddir"/module-setup.sh
    moddir=$_moddir depends
    _ret=$?
    unset "${module_functions[@]}"
    return "$_ret"
}

# module_cmdline <dracut module> [<module path>]
# execute the cmdline() function of module-setup.sh of <dracut module>
# shellcheck disable=SC2317,SC2329
module_cmdline() {
    local _moddir=$2
    local _ret
    [[ -z $_moddir ]] && _moddir=$(dracut_module_path "$1")
    [[ -f $_moddir/module-setup.sh ]] || return 1
    unset "${module_functions[@]}"
    cmdline() { :; }
    # shellcheck disable=SC1090
    . "$_moddir"/module-setup.sh
    moddir="$_moddir" cmdline
    _ret=$?
    unset "${module_functions[@]}"
    return $_ret
}

# module_config <dracut module> [<module path>]
# execute the config() function of module-setup.sh of <dracut module>
# shellcheck disable=SC2317,SC2329
module_config() {
    local _moddir=$2
    local _ret
    [[ -z $_moddir ]] && _moddir=$(dracut_module_path "$1")
    [[ -f $_moddir/module-setup.sh ]] || return 1
    unset "${module_functions[@]}"
    config() { :; }
    # shellcheck disable=SC1090
    . "$_moddir"/module-setup.sh
    moddir="$_moddir" config
    _ret=$?
    unset "${module_functions[@]}"
    return $_ret
}

# module_install <dracut module> [<module path>]
# execute the install() function of module-setup.sh of <dracut module>
# shellcheck disable=SC2317,SC2329
module_install() {
    local _moddir=$2
    local _ret
    [[ -z $_moddir ]] && _moddir=$(dracut_module_path "$1")
    [[ -f $_moddir/module-setup.sh ]] || return 1
    unset "${module_functions[@]}"
    install() { :; }
    # shellcheck disable=SC1090
    . "$_moddir"/module-setup.sh
    moddir="$_moddir" install
    _ret=$?
    unset "${module_functions[@]}"
    return $_ret
}

# module_installkernel <dracut module> [<module path>]
# execute the installkernel() function of module-setup.sh of <dracut module>
# shellcheck disable=SC2317,SC2329
module_installkernel() {
    local _moddir=$2
    local _ret
    [[ -z $_moddir ]] && _moddir=$(dracut_module_path "$1")
    [[ -f $_moddir/module-setup.sh ]] || return 1
    unset "${module_functions[@]}"
    installkernel() { :; }
    # shellcheck disable=SC1090
    . "$_moddir"/module-setup.sh
    moddir="$_moddir" installkernel
    _ret=$?
    unset "${module_functions[@]}"
    return $_ret
}

# check_mount <dracut module> [<use_as_dep>] [<module path>]
# check_mount checks, if a dracut module is needed for the given
# device and filesystem types in "${host_fs_types[@]}"
# shellcheck disable=SC2317,SC2329
check_mount() {
    local _mod=$1
    local _moddir=$3
    local _ret
    local _moddep

    [[ -z $_moddir ]] && _moddir=$(dracut_module_path "$1")
    [ "${#host_fs_types[@]}" -le 0 ] && return 1

    # If we are already scheduled to be loaded, no need to check again.
    [[ " $mods_to_load " == *\ $_mod\ * ]] && return 0
    [[ " $mods_checked_as_dep " == *\ $_mod\ * ]] && return 1

    # This should never happen, but...
    [[ -d $_moddir ]] || return 1

    [[ $2 ]] || mods_checked_as_dep+=" $_mod "

    if [[ " $omit_dracutmodules " == *\ $_mod\ * ]]; then
        return 1
    fi

    if [[ " $dracutmodules $add_dracutmodules $force_add_dracutmodules" == *\ $_mod\ * ]]; then
        module_check_mount "$_mod" "$_moddir"
        _ret=$?

        # explicit module, so also accept _ret=255
        [[ $_ret == 0 || $_ret == 255 ]] || return 1
    else
        # module not in our list
        if [[ $dracutmodules == all ]]; then
            # check, if we can and should install this module
            module_check_mount "$_mod" "$_moddir" || return 1
        else
            # skip this module
            return 1
        fi
    fi

    for _moddep in $(module_depends "$_mod" "$_moddir"); do
        # handle deps as if they were manually added
        [[ " $dracutmodules " == *\ $_mod\ * ]] \
            && [[ " $dracutmodules " != *\ $_moddep\ * ]] \
            && dracutmodules+=" $_moddep "
        [[ " $add_dracutmodules " == *\ $_mod\ * ]] \
            && [[ " $add_dracutmodules " != *\ $_moddep\ * ]] \
            && add_dracutmodules+=" $_moddep "
        [[ " $force_add_dracutmodules " == *\ $_mod\ * ]] \
            && [[ " $force_add_dracutmodules " != *\ $_moddep\ * ]] \
            && force_add_dracutmodules+=" $_moddep "
        # if a module we depend on fail, fail also
        if ! check_module "$_moddep"; then
            derror "Module '$_mod' depends on module '$_moddep', which can't be installed"
            return 1
        fi
    done

    [[ " $mods_to_load " == *\ $_mod\ * ]] \
        || mods_to_load+=" $_mod "

    return 0
}

# check_module <dracut module> [<use_as_dep>] [<module path>]
# check if a dracut module is to be used in the initramfs process
# if <use_as_dep> is set, then the process also keeps track
# that the modules were checked for the dependency tracking process
# shellcheck disable=SC2317,SC2329
check_module() {
    local _mod=$1
    local _moddir=$3
    local _ret
    local _moddep

    [[ -z $_moddir ]] && _moddir=$(dracut_module_path "$1")
    # If we are already scheduled to be loaded, no need to check again.
    [[ " $mods_to_load " == *\ $_mod\ * ]] && return 0
    [[ " $mods_checked_as_dep " == *\ $_mod\ * ]] && return 1

    # This should never happen, but...
    [[ -d $_moddir ]] || return 1

    [[ $2 ]] || mods_checked_as_dep+=" $_mod "

    if [[ " $omit_dracutmodules " == *\ $_mod\ * ]]; then
        if [[ " $force_add_dracutmodules " != *\ $_mod\ * ]]; then
            ddebug "Module '$_mod' will not be installed, because it's in the list to be omitted!"
            return 1
        fi
    fi

    if [[ " $dracutmodules $add_dracutmodules $force_add_dracutmodules $prefer_dracutmodules" == *\ $_mod\ * ]]; then
        if [[ " $dracutmodules $force_add_dracutmodules " == *\ $_mod\ * ]]; then
            module_check "$_mod" 1 "$_moddir"
            _ret=$?
        else
            module_check "$_mod" 0 "$_moddir"
            _ret=$?
        fi
        # explicit or preferred module, so accept _ret=0 and _ret=255
        [[ $_ret == 0 || $_ret == 255 ]] || return 1
    else
        # module not in our list
        if [[ $dracutmodules == all ]]; then
            # check, if we can and should install this module
            module_check "$_mod" 0 "$_moddir"
            _ret=$?
            if [[ $_ret != 0 ]]; then
                [[ $2 ]] && return 1
                [[ $_ret != 255 ]] && return 1
            fi
        else
            # skip this module
            return 1
        fi
    fi

    for _moddep in $(module_depends "$_mod" "$_moddir"); do
        # handle deps as if they were manually added
        [[ " $dracutmodules " == *\ $_mod\ * ]] \
            && [[ " $dracutmodules " != *\ $_moddep\ * ]] \
            && dracutmodules+=" $_moddep "
        [[ " $add_dracutmodules " == *\ $_mod\ * ]] \
            && [[ " $add_dracutmodules " != *\ $_moddep\ * ]] \
            && add_dracutmodules+=" $_moddep "
        [[ " $prefer_dracutmodules " == *\ $_mod\ * ]] \
            && [[ " $prefer_dracutmodules " != *\ $_moddep\ * ]] \
            && prefer_dracutmodules+=" $_moddep "
        [[ " $force_add_dracutmodules " == *\ $_mod\ * ]] \
            && [[ " $force_add_dracutmodules " != *\ $_moddep\ * ]] \
            && force_add_dracutmodules+=" $_moddep "
        # if a module we depend on fail, fail also
        if ! check_module "$_moddep"; then
            derror "Module '$_mod' depends on module '$_moddep', which can't be installed"
            return 1
        fi
    done

    [[ " $mods_to_load " == *\ $_mod\ * ]] \
        || mods_to_load+=" $_mod "

    return 0
}

# for_each_module_dir <func>
# execute "<func> <dracut module> 1 <module path>"
for_each_module_dir() {
    local _modcheck
    local _mod
    local _moddir
    local _func
    local _reason
    _func=$1
    for _moddir in "$dracutbasedir/modules.d"/[0-9][0-9]*; do
        [[ -e $_moddir/module-setup.sh ]] || continue
        _mod=${_moddir##*/}
        _mod=${_mod#[0-9][0-9]}
        $_func "$_mod" 1 "$_moddir"
    done

    # Report any missing dracut modules, the user has specified
    _modcheck="$add_dracutmodules $force_add_dracutmodules"
    [[ $dracutmodules != all ]] && _modcheck="$_modcheck $dracutmodules"
    for _mod in $_modcheck; do
        [[ " $mods_to_load " == *\ $_mod\ * ]] && continue

        [[ " $force_add_dracutmodules " != *\ $_mod\ * ]] \
            && [[ " $dracutmodules " != *\ $_mod\ * ]] \
            && [[ " $omit_dracutmodules " == *\ $_mod\ * ]] \
            && continue

        [[ -d $(echo "$dracutbasedir/modules.d"/[0-9][0-9]"$_mod") ]] \
            && _reason="installed" \
            || _reason="found"
        derror "Module '$_mod' cannot be $_reason."
        [[ " $force_add_dracutmodules " == *\ $_mod\ * ]] && exit 1
        [[ " $dracutmodules " == *\ $_mod\ * ]] && exit 1
        [[ " $add_dracutmodules " == *\ $_mod\ * ]] && exit 1
    done
}

dracut_kernel_post() {
    local dstdir="${dstdir:-"$initdir"}"

    if [ -d "${dstdir}"/lib/firmware/amdgpu/ ]; then
        # AMDGPU firmware stripping: Remove unlikely or impossible firmware on
        # a platform-specific basis to save space - this is the largest set of
        # firmware in the linux-firmware.git tree.
        #
        # To update the list of prefixes below:
        #
        #   1. Look for (grep) MODULE_FIRMWARE in /drivers/gpu/drm/amd (please
        #      note that AMD does not always use the file name to the firmware
        #      as parameter to this macro.
        #   2. Reference "Misc AMDGPU driver information"[^1], Wikipedia, and
        #      TechPowerUp to determine which class certain set(s) of firmware
        #      belong out of the list below.
        #   3. Refer to manufacturers and/or OEM contacts for state of support
        #      (some should be obvious - there is no non-x86 APUs - yet?).
        #
        # [^1]: https://docs.kernel.org/gpu/amdgpu/driver-misc.html

        # APU-specific firmware.
        _apu_prefix=" \
            cyan_skillfish2 kabini kaveri mullins picasso raven renoir vangogh"
        # AMD Instinct firmware.
        _mi_prefix="aldebaran arcturus"
        # Mobile firmware.
        _mobile_prefix="hainan stoney topaz"
        # Some firmware (non-x86/ARM platforms with no x86-64 GOP support/
        # emulation) are unlikely to support post-GCN 4.0 cards. Firmware found on
        # MIPS-based Loongson 3 boards with x86 GOP emulation support are known to
        # crash with these cards installed.
        _post_gcn4_prefix=" \
            beige_goby dcn dimgrey_cavefish gc green_sardine navi navy_flounder \
            psp sdma_4 sdma_5 sdma_6 sdma_7 sienna_cichlid vega vpe yellow_carp"

        # To avoid the directory being removed if for some reason a prefix variable
        # was not defined.
        cd "${dstdir}"/lib/firmware/amdgpu/ \
            || dfatal "AMDGPU firmware directory exists but is inaccessible!"

        # Using `rm -f' below as some distribution may not ship all firmware.

        # Non-x86 APU is not a thing (yet).
        if [[ ${DRACUT_ARCH} != x86_64 ]]; then
            ddebug "Removing AMDGPU firmware unused by non-x86-64 systems ..."
            for _amdgpu_prefix in ${_apu_prefix}; do
                rm -f "${_amdgpu_prefix}"*
            done
        fi

        if [[ ${DRACUT_ARCH} == arm64 ]]; then
            ddebug "Removing AMDGPU firmware unused by AArch64 systems ..."
            for _amdgpu_prefix in ${_mobile_prefix}; do
                rm -f "${_amdgpu_prefix}"*
            done
        elif [[ ${DRACUT_ARCH} == mips64 ]]; then
            # No post-GCN 4.0 support - crashes firmware.
            # Mobile AMD GPUs likely.
            ddebug "Removing AMDGPU firmware unused by MIPS64 (Loongson 3) systems ..."
            for _amdgpu_prefix in \
                ${_mi_prefix} ${_post_gcn4_prefix}; do
                rm -f "${_amdgpu_prefix}"*
            done
        fi
    fi

    for _f in modules.builtin modules.builtin.alias modules.builtin.modinfo modules.order; do
        [[ -e $srcmods/$_f ]] && inst_simple "$srcmods/$_f" "/lib/modules/$kernel/$_f"
    done

    # generate module dependencies for the initrd
    if [[ -d $dstdir/lib/modules/$kernel ]] \
        && ! depmod -a -b "$dstdir" "$kernel"; then
        dfatal "\"depmod -a $kernel\" failed."
        exit 1
    fi

}

if [[ "$(ln --help)" == *--relative* ]]; then
    # shellcheck disable=SC2329
    ln_r() {
        local dstdir="${dstdir:-"$initdir"}"
        ln -sfnr "${dstdir}/$1" "${dstdir}/$2"
    }
else
    # shellcheck disable=SC2329
    ln_r() {
        local dstdir="${dstdir:-"$initdir"}"
        local _source=$1
        local _dest=$2
        [[ -d ${_dest%/*} ]] && _dest=$(readlink -f "${_dest%/*}")/${_dest##*/}
        ln -sfn -- "$(convert_abs_rel "${_dest}" "${_source}")" "${dstdir}/${_dest}"
    }
fi

if [[ $persistent_policy == "mapper" ]]; then
    unset persistent_policy
elif [[ -n $persistent_policy && ! -d "/dev/disk/${persistent_policy}" ]]; then
    dwarn "Invalid persistent policy, your system does not have a /dev/disk/${persistent_policy} directory."
    unset persistent_policy
fi

CPIO=cpio
if command -v 3cpio > /dev/null; then
    if threecpio_help_output=$(3cpio --help); then
        if [[ $threecpio_help_output == *--create* ]]; then
            CPIO=3cpio
        else
            dinfo "3cpio does not support --create. Falling back to cpio."
        fi
    elif command -v cpio > /dev/null; then
        dwarning "Calling '3cpio --help' failed. Cannot check if 3cpio supports --create. Falling back to cpio."
    else
        dwarning "Calling '3cpio --help' failed. Cannot check if 3cpio supports --create."
        CPIO=3cpio
    fi
fi

if [[ $enhanced_cpio == "yes" ]]; then
    enhanced_cpio="$(command -v dracut-cpio)"
    if [[ $threecpio_help_output == *--data-align* ]]; then
        # align based on statfs optimal transfer size
        cpio_align=$(stat -f -c "%s" -- "$initdir")
        unset enhanced_cpio
    elif [[ -x $enhanced_cpio ]]; then
        # align based on statfs optimal transfer size
        cpio_align=$(stat -f -c "%s" -- "$initdir")
    else
        dinfo "--enhanced-cpio ignored due to lack of 3cpio >= 0.10 or dracut-cpio"
        unset enhanced_cpio
    fi
else
    unset enhanced_cpio
fi
unset threecpio_help_output

case $nvmf_nbft_mode in
    nbft | match | static) ;;
    "")
        nvmf_nbft_mode=match
        ;;
    *)
        derror "Invalid value \"$nvmf_nbft_mode\" for nvmf_nbft_mode. Assuming \"match\"."
        nvmf_nbft_mode=match
        ;;
esac

if [[ $no_kernel != yes ]] && ! [[ -d $srcmods ]]; then
    dfatal "Cannot find module directory $srcmods"
    dfatal "and --no-kernel was not specified"
    exit 1
fi

if ! check_kernel_config CONFIG_BLK_DEV_INITRD; then
    echo "This kernel doesn't support initramfs, skipping generation"
    exit 0
fi

dracutfunctions=$dracutbasedir/dracut-functions.sh
export dracutfunctions

((${#drivers_l[@]})) && drivers="${drivers_l[*]}"
drivers=${drivers//-/_}

((${#add_drivers_l[@]})) && add_drivers+=" ${add_drivers_l[*]} "
add_drivers=${add_drivers//-/_}

((${#force_drivers_l[@]})) && force_drivers+=" ${force_drivers_l[*]} "
force_drivers=${force_drivers//-/_}

((${#omit_drivers_l[@]})) && omit_drivers+=" ${omit_drivers_l[*]} "
omit_drivers=${omit_drivers//-/_}

((${#kernel_cmdline_l[@]})) && kernel_cmdline+=" ${kernel_cmdline_l[*]} "

omit_drivers_corrected=""
for d in $omit_drivers; do
    [[ " $drivers $add_drivers " == *\ $d\ * ]] && continue
    [[ " $drivers $force_drivers " == *\ $d\ * ]] && continue
    omit_drivers_corrected+="^$d$|"
done
omit_drivers="${omit_drivers_corrected%|}"
unset omit_drivers_corrected

# prepare args for logging
for ((i = 0; i < ${#dracut_args[@]}; i++)); do
    [[ ${dracut_args[i]} == *\ * ]] \
        && dracut_args[i]="\"${dracut_args[i]}\""
    #" keep vim happy
done

dinfo "Executing: $dracut_cmd ${dracut_args[*]}"

[[ $do_list == yes ]] && {
    for mod in "$dracutbasedir"/modules.d/*; do
        [[ -e $mod/module-setup.sh ]] || continue
        printf "%s\n" "${mod##*/??}"
    done
    exit 0
}

# This is kinda legacy -- eventually it should go away.
case $dracutmodules in
    "" | auto) dracutmodules="all" ;;
esac

abs_outfile=$(readlink -f "$outfile") && outfile="$abs_outfile"

# Helper function to set global variables
# set_global_var <pkg_config> <pkg_var[:exported_var]> <value[:check_file]> [<value[:check_file]>] ...
set_global_var() {
    local _pkgconfig="$1"
    local _pkgvar="${2%:*}"
    local _var="${2#*:}"
    if [[ $_pkgvar == modversion ]]; then
        local _vararg=--modversion
    else
        local _vararg=--variable=$_pkgvar
    fi
    [[ -z ${!_var} || ($3 == /* && ! -d ${dracutsysrootdir-}${!_var}) ]] \
        && export "$_var"="$($PKG_CONFIG "$_pkgconfig" "$_vararg" 2> /dev/null)"
    if [[ -z ${!_var} || ($3 == /* && ! -d ${dracutsysrootdir-}${!_var}) ]]; then
        shift 2
        if (($# == 1)); then
            export "$_var"="$1"
        else
            local _val
            for _val in "$@"; do
                _check=${_val##*:}
                _val=${_val%:*}
                [[ -e ${dracutsysrootdir-}${_check} ]] && export "$_var"="$_val"
            done
        fi
    fi
}

# dbus global variables
set_global_var "dbus" "dbus" "/usr/share/dbus-1"
[[ $hostonly ]] && set_global_var "dbus" "dbusconfdir" "/etc/dbus-1"
set_global_var "dbus" "dbusinterfaces" "${dbus}/interfaces"
[[ $hostonly ]] && set_global_var "dbus" "dbusinterfacesconfdir" "${dbusconfdir}/interfaces"
set_global_var "dbus" "dbusservices" "${dbus}/services"
[[ $hostonly ]] && set_global_var "dbus" "dbusservicesconfdir" "${dbusconfdir}/services"
set_global_var "dbus" "dbussession" "${dbus}/session.d"
[[ $hostonly ]] && set_global_var "dbus" "dbussessionconfdir" "${dbusconfdir}/session.d"
set_global_var "dbus" "dbussystem" "${dbus}/system.d"
[[ $hostonly ]] && set_global_var "dbus" "dbussystemconfdir" "${dbusconfdir}/system.d"
set_global_var "dbus" "dbussystemservices" "${dbus}/system-services"
[[ $hostonly ]] && set_global_var "dbus" "dbussystemservicesconfdir" "${dbusconfdir}/system-services"

# udev global variables
set_global_var "udev" "udevdir" "/lib/udev:/lib/udev/ata_id" "/usr/lib/udev:/usr/lib/udev/ata_id"
[[ $hostonly ]] && set_global_var "udev" "udevconfdir" "/etc/udev"
set_global_var "udev" "udevrulesdir" "${udevdir}/rules.d"

# systemd global variables
set_global_var "systemd" "prefix:systemdprefix" "/usr"
set_global_var "systemd" "systemdutildir" "/lib/systemd:/lib/systemd/systemd-udevd" "/usr/lib/systemd:/usr/lib/systemd/systemd-udevd"
[[ $hostonly ]] && set_global_var "systemd" "systemdutilconfdir" "/etc/systemd"
set_global_var "systemd" "environment" "/usr/lib/environment.d"
set_global_var "systemd" "modulesload" "/usr/lib/modules-load.d"
[[ $hostonly ]] && set_global_var "systemd" "modulesloadconfdir" "/etc/modules-load.d"
set_global_var "systemd" "sysctld" "/usr/lib/sysctl.d"
[[ $hostonly ]] && set_global_var "systemd" "sysctlconfdir" "/etc/sysctl.d"
set_global_var "systemd" "systemdcatalog" "${systemdutildir}/catalog"
set_global_var "systemd" "systemdnetwork" "${systemdutildir}/network"
[[ $hostonly ]] && set_global_var "systemd" "systemdnetworkconfdir" "${systemdutilconfdir}/network"
set_global_var "systemd" "systemdntpunits" "${systemdutildir}/ntp-units.d"
[[ $hostonly ]] && set_global_var "systemd" "systemdntpunitsconfdir" "${systemdutilconfdir}/ntp-units.d"
set_global_var "systemd" "systemdportable" "${systemdutildir}/portable"
set_global_var "systemd" "systemdsystemunitdir" "${systemdutildir}/system"
[[ $hostonly ]] && set_global_var "systemd" "systemdsystemconfdir" "${systemdutilconfdir}/system"
set_global_var "systemd" "systemduser" "${systemdutildir}/user"
set_global_var "systemd" "sysusers" "/usr/lib/sysusers.d"
[[ $hostonly ]] && set_global_var "systemd" "sysusersconfdir" "/etc/sysusers.d"
set_global_var "systemd" "tmpfilesdir" "/lib/tmpfiles.d" "/usr/lib/tmpfiles.d"
set_global_var "systemd" "modversion:systemdversion" "0"

# libkmod global variables
set_global_var "libkmod" "depmodd" "/usr/lib/depmod.d"
[[ $hostonly ]] && set_global_var "libkmod" "depmodconfdir" "/etc/depmod.d"

# Modules should check for JSON support in dracut-install before using it.
DRACUT_INSTALL_JSON=
$DRACUT_INSTALL --json-supported &> /dev/null && DRACUT_INSTALL_JSON=1

# systemd started declaring its dlopen dependencies in v256. Checking for these
# requires JSON support in dracut-install, provided by libsystemd v257. The
# version in the sysroot may be different to the one used by dracut-install.
USE_SYSTEMD_DLOPEN_DEPS=
# shellcheck disable=SC2034 # USE_SYSTEMD_DLOPEN_DEPS is used in modules
[[ $DRACUT_INSTALL_JSON && ${systemdversion%%.*} -ge 256 ]] && USE_SYSTEMD_DLOPEN_DEPS=1

if [[ $no_kernel != yes ]] && [[ -d $srcmods ]]; then
    if ! [[ -f $srcmods/modules.dep ]]; then
        if [[ -n "$(find "$srcmods" -name '*.ko*')" ]]; then
            dfatal "$srcmods/modules.dep is missing. Did you run depmod?"
            exit 1
        else
            dwarn "$srcmods/modules.dep is missing. Did you run depmod?"
        fi
    fi
fi

resolve_file_or_uri() {
    local var_name
    local type
    local path
    var_name="$1"
    type="$2"
    input=${!var_name}
    path="${dracutsysrootdir-}$(path_rel_to_abs "$input")"

    if [[ -f $path && -s $path ]]; then
        # treat as file first, in case an existing file name happens to look like a URI
        printf -v "$var_name" '%s' "$path"
        return 0
    elif [[ $type == "provider" && $input =~ ^[A-Za-z][A-Za-z0-9+.-]*: ]] || [[ $type == "engine" ]]; then
        return 0
    fi

    return 1
}

if ! [[ $print_cmdline ]] && ! [[ $printconfig ]]; then
    if [[ -f $outfile && ! $force ]]; then
        dfatal "Will not override existing initramfs ($outfile) without --force"
        exit 1
    fi

    outdir=${outfile%/*}
    [[ $outdir ]] || outdir="/"

    if [[ ! -d $outdir ]]; then
        dfatal "Can't write to $outdir: Directory $outdir does not exist or is not accessible."
        exit 1
    elif [[ ! -w $outdir ]]; then
        dfatal "No permission to write to $outdir."
        exit 1
    elif [[ -f $outfile && ! -w $outfile ]]; then
        dfatal "No permission to write $outfile."
        exit 1
    fi

    if [[ $loginstall ]]; then
        if ! mkdir -p "$loginstall"; then
            dfatal "Could not create directory to log installed files to '$loginstall'."
            exit 1
        fi
        loginstall=$(readlink -f "$loginstall")
    fi

    if [[ $uefi == yes ]]; then
        if [[ -n $uefi_signing_provider && -n $uefi_signing_engine ]]; then
            dfatal "'uefi_signing_provider' and 'uefi_signing_engine' cannot both be set."
            exit 1
        fi

        # maintains backwards-compatibility with configurations using the old 'uefi_secureboot_engine'
        if [[ -n $uefi_signing_engine && -n $uefi_secureboot_engine ]]; then
            dfatal "'uefi_signing_engine' and 'uefi_secureboot_engine' cannot both be set. Prefer 'uefi_signing_engine', as the latter is deprecated."
            exit 1
        elif [[ -n $uefi_secureboot_engine ]]; then
            dwarn "Setting 'uefi_signing_engine' to the value of 'uefi_secureboot_engine', as the latter is deprecated."
            uefi_signing_engine=$uefi_secureboot_engine
        fi

        if [[ -n $uefi_secureboot_key && -z $uefi_secureboot_cert ]] || [[ -z $uefi_secureboot_key && -n $uefi_secureboot_cert ]]; then
            dfatal "Need 'uefi_secureboot_key' and 'uefi_secureboot_cert' both to be set."
            exit 1
        fi

        if [[ -z $uefi_secureboot_cert_name && -n $uefi_secureboot_cert_dir ]]; then
            dfatal "Need 'uefi_secureboot_cert_name' to be set when 'uefi_secureboot_cert_dir is set."
            exit 1
        fi

        if [[ -z $uefi_secureboot_tool ]]; then
            if [[ -n $uefi_secureboot_key && -n $uefi_secureboot_cert ]]; then
                if [[ -z $uefi_signing_provider && -z $uefi_cert_provider ]]; then
                    uefi_secureboot_tool=sbsign
                elif [[ -n $uefi_signing_provider || -n $uefi_cert_provider ]]; then
                    uefi_secureboot_tool=systemd-sbsign
                fi
            elif [[ -n $uefi_secureboot_cert_name ]]; then
                uefi_secureboot_tool=pesign
            fi

            if [[ -n $uefi_secureboot_tool ]]; then
                dinfo "*** Automatically setting '${uefi_secureboot_tool}' as the Secure Boot signing tool inferred from the set configuration ***"
            fi
        fi

        if [[ -n $uefi_secureboot_tool ]]; then
            if [[ ! $uefi_secureboot_tool =~ ^(sbsign|pesign|systemd-sbsign)$ ]]; then
                dfatal "${uefi_secureboot_tool} is not a supported signing tool."
                exit 1
            elif { [[ $uefi_secureboot_tool == "systemd-sbsign" && ! -x "${dracutsysrootdir-}${systemdutildir}/systemd-sbsign" ]] && ! command -v systemd-sbsign; } \
                || { [[ $uefi_secureboot_tool != "systemd-sbsign" ]] && ! command -v "$uefi_secureboot_tool" &> /dev/null; }; then
                dfatal "Need '$uefi_secureboot_tool' to create a signed executable."
                exit 1
            fi
        fi

        if [[ $uefi_secureboot_tool =~ ^(sbsign|systemd-sbsign)$ && -z $uefi_secureboot_key && -z $uefi_secureboot_cert ]]; then
            dfatal "'uefi_secureboot_key' and 'uefi_secureboot_cert' needs to be set when using signing tool '${uefi_secureboot_tool}'"
            exit 1
        elif [[ ! $uefi_secureboot_tool =~ ^(sbsign|systemd-sbsign)$ && -n $uefi_secureboot_key && -n $uefi_secureboot_cert ]]; then
            dfatal "Cannot use 'uefi_secureboot_key' and 'uefi_secureboot_cert' with signing tool '${uefi_secureboot_tool}'"
            exit 1
        fi

        if [[ $uefi_secureboot_tool == "pesign" && -z $uefi_secureboot_cert_name ]]; then
            dfatal "'uefi_secureboot_cert_name' needs to be set to use signing tool '${uefi_secureboot_tool}'"
            exit 1
        elif [[ $uefi_secureboot_tool != "pesign" ]] && [[ -n $uefi_secureboot_cert_name || -n $uefi_secureboot_cert_dir ]]; then
            dfatal "Cannot use 'uefi_secureboot_cert_name' or 'uefi_secureboot_cert_dir' with signing tool '${uefi_secureboot_tool}'"
            exit 1
        fi

        # input validation
        case $uefi_secureboot_tool in
            sbsign)
                if ! resolve_file_or_uri \
                    "uefi_secureboot_key" \
                    "${uefi_signing_engine:+engine}"; then
                    if [[ -z $uefi_signing_engine ]]; then
                        dfatal "'uefi_secureboot_key' must be set to a path of a non-empty file when using ${uefi_secureboot_tool}."
                        exit 1
                    fi
                fi

                if ! resolve_file_or_uri \
                    "uefi_secureboot_cert"; then
                    dfatal "'uefi_secureboot_cert' must be set to a path of a non-empty file when using ${uefi_secureboot_tool}."
                    exit 1
                fi
                ;;
            systemd-sbsign)
                if ! resolve_file_or_uri \
                    "uefi_secureboot_key" \
                    "${uefi_signing_provider:+provider}" \
                    "${uefi_signing_engine:+engine}"; then
                    if [[ -n $uefi_signing_provider ]]; then
                        dfatal "'uefi_secureboot_key' must be set to a valid URI or a path of a non-empty file when using ${uefi_secureboot_tool} with a signing provider."
                        exit 1
                    elif [[ -z $uefi_signing_engine ]]; then
                        dfatal "'uefi_secureboot_key' must be set to a path of a non-empty file when using ${uefi_secureboot_tool}."
                        exit 1
                    fi
                fi

                if ! resolve_file_or_uri \
                    "uefi_secureboot_cert" \
                    "${uefi_cert_provider:+provider}"; then
                    if [[ -n $uefi_cert_provider ]]; then
                        dfatal "'uefi_secureboot_cert' must be set to a valid URI or a path of a non-empty file when using ${uefi_secureboot_tool} with a certificate provider."
                        exit 1
                    else
                        dfatal "'uefi_secureboot_cert' must be set to a path of a non-empty file when using ${uefi_secureboot_tool}."
                        exit 1
                    fi
                fi

                ;;
            pesign)
                if [[ -n $uefi_secureboot_cert_dir && ! -d "${dracutsysrootdir-}${uefi_secureboot_cert_dir}" ]]; then
                    dfatal "Need 'uefi_secureboot_cert_dir' to be set to a directory."
                    exit 1
                elif [[ -n $uefi_secureboot_cert_dir ]]; then
                    uefi_secureboot_cert_dir="${dracutsysrootdir-}${uefi_secureboot_cert_dir}"
                fi
                ;;
        esac

        if ((${#uefi_pcr_public_keys[@]})) && ((${#uefi_pcr_private_keys[@]} != ${#uefi_pcr_public_keys[@]})); then
            dfatal "Number of keys in 'uefi_pcr_private_keys' must match the number of keys in 'uefi_pcr_public_keys'"
            exit 1
        fi

        if ((${#uefi_pcr_certs[@]})) && ((${#uefi_pcr_private_keys[@]} != ${#uefi_pcr_certs[@]})); then
            dfatal "Number of keys in 'uefi_pcr_private_keys' must match the number of keys in 'uefi_pcr_certs'"
            exit 1
        fi

        if ((${#uefi_pcr_policies[@]})) && ((${#uefi_pcr_private_keys[@]} != ${#uefi_pcr_policies[@]})); then
            dfatal "Number of keys in 'uefi_pcr_private_keys' must match the number of phase paths in 'uefi_pcr_policies'"
            exit 1
        fi

        if ((${#uefi_pcr_policyrefs[@]})) && ((${#uefi_pcr_private_keys[@]} != ${#uefi_pcr_policyrefs[@]})); then
            dfatal "Number of keys in 'uefi_pcr_private_keys' must match the number of policy reference names in 'uefi_pcr_policyrefs'"
            exit 1
        fi

        if ((${#uefi_pcr_public_keys[@]} && ${#uefi_pcr_certs[@]})); then
            dfatal "'uefi_pcr_public_keys' and 'uefi_pcr_certs' cannot both be set."
            exit 1
        fi

        if ((${#uefi_pcr_private_keys[@]})) \
            && { ! command -v systemd-measure &> /dev/null && [[ ! -x "${dracutsysrootdir-}${systemdutildir}/systemd-measure" ]]; }; then
            dfatal "Need 'systemd-measure' to produce a TPM PCR 11 signature to embed into a UEFI executable."
            exit 1
        fi

        if { ((${#uefi_pcr_private_keys[@]} && ! ${#uefi_pcr_public_keys[@]})) || ((${#uefi_pcr_certs[@]})); } \
            && { ! command -v systemd-keyutil &> /dev/null && [[ ! -x "${dracutsysrootdir-}${systemdutildir}/systemd-keyutil" ]]; }; then
            dfatal "Need 'systemd-keyutil' to produce a TPM PCR 11 signature to embed into a UEFI executable."
            exit 1
        fi

        if ((${#uefi_pcr_private_keys[@]} && ! ${#uefi_pcr_certs[@]})) && [[ -n $uefi_signing_provider || -n $uefi_signing_engine ]]; then
            dfatal "Need 'uefi_pcr_certs' to be set when 'uefi_signing_provider' or 'uefi_signing_engine' is set."
            exit 1
        fi

        if ((${#uefi_pcr_private_keys[@]} && ! ${#uefi_pcr_certs[@]})) && [[ -n $uefi_cert_provider ]]; then
            dfatal "Need 'uefi_pcr_certs' to be set when 'uefi_cert_provider' is set."
            exit 1
        fi

        if ((${#uefi_pcr_private_keys[@]})) && [[ ! -d /sys/class/tpm/tpm0 ]]; then
            dfatal "Need a TPM 2.0 device to produce a signed PCR 11 signature."
            exit 1
        fi

        for ((i = 0; i < ${#uefi_pcr_private_keys[@]}; i++)); do
            if ! resolve_file_or_uri \
                "uefi_pcr_private_keys[$i]" \
                "${uefi_signing_provider:+provider}" \
                "${uefi_signing_engine:+engine}"; then
                dfatal "Invalid key found in 'uefi_pcr_private_keys'"
                if [[ -n $uefi_signing_provider ]]; then
                    dfatal "'${uefi_pcr_private_keys[$i]}' is not a valid URI or a path of a non-empty file."
                    exit 1
                elif [[ -z $uefi_signing_engine ]]; then
                    dfatal "'${uefi_pcr_private_keys[$i]}' is not a valid path of a non-empty file."
                    exit 1
                fi
            fi
        done

        for ((i = 0; i < ${#uefi_pcr_certs[@]}; i++)); do
            if ! resolve_file_or_uri \
                "uefi_pcr_certs[$i]" \
                "${uefi_cert_provider:+provider}"; then
                if [[ -n $uefi_cert_provider ]]; then
                    dfatal "Invalid certificate found in 'uefi_pcr_certs'"
                    dfatal "'${uefi_pcr_certs[$i]}' is not a valid URI or a path of a non-empty file."
                    exit 1
                else
                    dfatal "Invalid certificate found in 'uefi_pcr_certs'"
                    dfatal "'${uefi_pcr_certs[$i]}' is not a valid path to a non-empty file."
                    exit 1
                fi
            fi
        done

        for ((i = 0; i < ${#uefi_pcr_public_keys[@]}; i++)); do
            if [[ ! -s "${dracutsysrootdir-}${uefi_pcr_public_keys[$i]}" ]]; then
                dfatal "Invalid public key found in 'uefi_pcr_public_keys'"
                dfatal "'${uefi_pcr_public_keys[$i]}' is not a valid path to a non-empty file."
                exit 1
            else
                uefi_pcr_public_keys[i]="${dracutsysrootdir-}${uefi_pcr_public_keys[i]}"
            fi
        done

        if [[ $uefi_secureboot_tool != "systemd-sbsign" && -n $uefi_signing_provider ]] && ((! ${#uefi_pcr_private_keys[@]})); then
            dwarn "Ignoring 'uefi_signing_provider' as no relevant Secure Boot or PCR 11 signature configuration is found."
        fi

        if [[ ! $uefi_secureboot_tool =~ ^(sbsign|systemd-sbsign)$ && -n $uefi_signing_engine ]] && ((! ${#uefi_pcr_private_keys[@]})); then
            dwarn "Ignoring 'uefi_signing_engine' as no relevant Secure Boot or PCR 11 signature configuration is found."
        fi

        if [[ $uefi_secureboot_tool != "systemd-sbsign" && -n $uefi_cert_provider ]] && ((! ${#uefi_pcr_certs[@]})); then
            dwarn "Ignoring 'uefi_cert_provider' as no relevant Secure Boot or PCR 11 signature configuration is found."
        fi

        if [[ -n $uefi_pcr_banks ]] && ((! ${#uefi_pcr_private_keys[@]})); then
            dwarn "Ignoring 'uefi_pcr_banks' as no relevant PCR 11 signature configuration is found."
        fi

        if ((${#uefi_pcr_private_keys[@]})) && [[ $uefi_pcr_initrd_policy != "no" ]]; then
            uefi_pcr_initrd_policy="yes"
        else
            unset uefi_pcr_initrd_policy
        fi

        if ! command -v "${OBJCOPY:-objcopy}" &> /dev/null; then
            dfatal "Need 'objcopy' to create a UEFI executable"
            exit 1
        fi
        unset EFI_MACHINE_TYPE_NAME
        case "${DRACUT_ARCH}" in
            x86_64)
                EFI_MACHINE_TYPE_NAME=x64
                ;;
            i?86)
                EFI_MACHINE_TYPE_NAME=ia32
                ;;
            aarch64)
                EFI_MACHINE_TYPE_NAME=aa64
                ;;
            riscv64)
                EFI_MACHINE_TYPE_NAME=riscv64
                ;;
            loongarch64)
                EFI_MACHINE_TYPE_NAME=loongarch64
                ;;
            *)
                dfatal "Architecture '${DRACUT_ARCH}' not supported to create a UEFI executable"
                exit 1
                ;;
        esac

        if ! [[ -s $uefi_stub ]]; then
            uefi_stub="${dracutsysrootdir-}${systemdprefix}/lib/systemd/boot/efi/linux${EFI_MACHINE_TYPE_NAME}.efi.stub"
        fi

        if ! [[ -s $uefi_stub ]]; then
            dfatal "Can't find a uefi stub '$uefi_stub' to create a UEFI executable"
            exit 1
        fi

        if ! [[ $kernel_image ]]; then
            kernel_image=$(determine_kernel_image "$kernel")
        fi

        if ! [[ -s $kernel_image ]]; then
            dfatal "Can't find a kernel image '$kernel_image' to create a UEFI executable"
            exit 1
        fi
    fi
fi

if [[ $acpi_override == yes ]] && ! (check_kernel_config CONFIG_ACPI_TABLE_UPGRADE || check_kernel_config CONFIG_ACPI_INITRD_TABLE_OVERRIDE); then
    dwarn "Disabling ACPI override, because kernel does not support it. CONFIG_ACPI_INITRD_TABLE_OVERRIDE!=y or CONFIG_ACPI_TABLE_UPGRADE!=y"
    unset acpi_override
fi

if [[ $early_microcode == yes ]]; then
    if [[ ${hostonly-} ]]; then
        if [[ $(get_cpu_vendor) == "AMD" || $(get_cpu_vendor) == "Intel" ]]; then
            check_kernel_config CONFIG_MICROCODE || unset early_microcode
        else
            unset early_microcode
        fi
    else
        ! check_kernel_config CONFIG_MICROCODE \
            && unset early_microcode
    fi
    # Do not complain on non-x86 architectures as it makes no sense
    case "${DRACUT_ARCH}" in
        x86_64 | i?86)
            [[ $early_microcode != yes ]] \
                && dwarn "Disabling early microcode, because kernel does not support it. CONFIG_MICROCODE!=y"
            ;;
        *) ;;
    esac
fi

# Need to be able to have non-root users read stuff (rpcbind etc)
chmod 755 "$initdir"

declare -A host_fs_types=()
declare -a host_devs=()
declare -a root_devs=()
declare -a swap_devs=()
declare -a user_devs=()

for line in "${fstab_lines[@]}"; do
    # shellcheck disable=SC2086
    set -- $line
    dev="$1"
    #dev mp fs fsopts
    case "$dev" in
        UUID=*)
            dev=$(blkid -l -t "UUID=${dev#UUID=}" -o device)
            ;;
        LABEL=*)
            dev=$(blkid -l -t "LABEL=${dev#LABEL=}" -o device)
            ;;
        PARTUUID=*)
            dev=$(blkid -l -t "PARTUUID=${dev#PARTUUID=}" -o device)
            ;;
        PARTLABEL=*)
            dev=$(blkid -l -t "PARTLABEL=${dev#PARTLABEL=}" -o device)
            ;;
    esac
    [ -z "$dev" ] && dwarn "Bad fstab entry $*" && continue
    if [[ $3 == btrfs ]]; then
        for mp in $(findmnt --source "$1" -o TARGET -n); do
            for i in $(btrfs_devs "$mp"); do
                push_host_devs "$i"
            done
        done
    elif [[ $3 == zfs ]]; then
        for mp in $(zfs_devs "$1"); do
            push_host_devs "$mp"
        done
    fi
    push_user_devs "$dev"
    host_fs_types["$dev"]="$3"
done

for f in $add_fstab; do
    [[ -e $f ]] || continue
    while read -r dev rest || [ -n "$dev" ]; do
        push_host_devs "$dev"
    done < "$f"
done

for dev in $add_device; do
    push_user_devs "$dev"
done

if ((${#add_device_l[@]})); then
    add_device+=" ${add_device_l[*]} "
    push_user_devs "${add_device_l[@]}"
fi

if [[ ${hostonly-} ]] && [[ $hostonly_default_device != "no" ]]; then
    # in hostonly mode, determine all devices, which have to be accessed
    # and examine them for filesystem types

    for mp in \
        "/" \
        "/etc" \
        "/bin" \
        "/sbin" \
        "/lib" \
        "/lib64" \
        "/usr" \
        "/usr/bin" \
        "/usr/sbin" \
        "/usr/lib" \
        "/usr/lib64" \
        "/boot" \
        "/boot/efi" \
        "/boot/zipl" \
        "/efi"; do
        mp=$(readlink -f "${dracutsysrootdir-}$mp")
        mountpoint "$mp" > /dev/null 2>&1 || continue
        _dev=$(find_block_device "$mp")
        # shellcheck disable=SC2181
        if [[ $? -eq 0 ]]; then
            _bdev=$(readlink -f "/dev/block/$_dev")
            [[ -b $_bdev ]] && _dev=$_bdev
            [[ $mp == "/" ]] && root_devs+=("$_dev")
            push_host_devs "$_dev"
        fi
        if [[ $(find_mp_fstype "$mp") == btrfs ]]; then
            for i in $(btrfs_devs "$mp"); do
                [[ $mp == "/" ]] && root_devs+=("$i")
                push_host_devs "$i"
            done
        elif [[ $(find_mp_fstype "$mp") == zfs ]]; then
            for i in $(zfs_devs "$(findmnt -n -o SOURCE "$mp")"); do
                [[ $mp == "/" ]] && root_devs+=("$i")
                push_host_devs "$i"
            done
        fi

    done

    # TODO - with sysroot, /proc/swaps is not relevant
    if [[ -f /proc/swaps ]] && [[ -f ${dracutsysrootdir-}/etc/fstab ]]; then
        while read -r dev type rest || [ -n "$dev" ]; do
            [[ -b $dev ]] || continue
            [[ $type == "partition" ]] || continue

            while read -r _d _m _t _o _ || [ -n "$_d" ]; do
                [[ $_d == \#* ]] && continue
                [[ $_d ]] || continue
                [[ $_t != "swap" ]] && continue
                [[ $_m != "swap" ]] && [[ $_m != "none" ]] && continue
                [[ $_o == *noauto* ]] && continue
                _d=$(expand_persistent_dev "$_d")
                [[ $_d -ef $dev ]] || continue

                if [[ -f ${dracutsysrootdir-}/etc/crypttab ]]; then
                    while read -r _mapper _ _p _o || [ -n "$_mapper" ]; do
                        [[ $_mapper == \#* ]] && continue
                        [[ $_d -ef /dev/mapper/"$_mapper" ]] || continue
                        [[ "$_o" ]] || _o="$_p"
                        # skip entries with password files
                        [[ $_p == /* ]] && [[ -f $_p ]] && continue 2
                        # skip mkswap swap
                        [[ $_o == *swap* ]] && continue 2
                    done < "${dracutsysrootdir-}"/etc/crypttab
                fi

                _dev="$(readlink -f "$dev")"
                push_host_devs "$_dev"
                swap_devs+=("$_dev")
                break
            done < "${dracutsysrootdir-}"/etc/fstab
        done < /proc/swaps
    fi

    # collect all "x-initrd.mount" entries from /etc/fstab
    if [[ -f ${dracutsysrootdir-}/etc/fstab ]]; then
        while read -r _d _m _t _o _ || [ -n "$_d" ]; do
            [[ $_d == \#* ]] && continue
            [[ $_d ]] || continue
            [[ $_o != *x-initrd.mount* ]] && continue
            _dev=$(expand_persistent_dev "$_d")
            _dev="$(readlink -f "$_dev")"
            [[ -b $_dev ]] || continue

            push_host_devs "$_dev"
            if [[ $_t == btrfs ]]; then
                for i in $(btrfs_devs "$_m"); do
                    push_host_devs "$i"
                done
            elif [[ $_t == zfs ]]; then
                for i in $(zfs_devs "$_d"); do
                    push_host_devs "$i"
                done
            fi
        done < "${dracutsysrootdir-}"/etc/fstab
    fi
fi

unset m
unset rest

_get_fs_type() {
    [[ $1 ]] || return
    if [[ -b /dev/block/$1 ]]; then
        ID_FS_TYPE=$(get_fs_env "/dev/block/$1") && host_fs_types["$(readlink -f "/dev/block/$1")"]="$ID_FS_TYPE"
        return 1
    fi
    if [[ -b $1 ]]; then
        ID_FS_TYPE=$(get_fs_env "$1") && host_fs_types["$(readlink -f "$1")"]="$ID_FS_TYPE"
        return 1
    fi
    if fstype=$(find_dev_fstype "$1"); then
        host_fs_types["$1"]="$fstype"
        return 1
    fi
    return 1
}

for dev in "${host_devs[@]}" "${user_devs[@]}"; do
    _get_fs_type "$dev"
    check_block_and_slaves_all _get_fs_type "$(get_maj_min "$dev")"
done

for dev in "${!host_fs_types[@]}"; do
    [[ ${host_fs_types[$dev]} == "xfs" ]] || continue
    rootopts=$(find_dev_fsopts "$dev")
    if [[ ${host_fs_types[$dev]} == "xfs" ]]; then
        journaldev=$(fs_get_option "$rootopts" "logdev")
    fi
    if [[ $journaldev ]]; then
        dev="$(readlink -f "$dev")"
        push_host_devs "$dev"
        _get_fs_type "$dev"
        check_block_and_slaves_all _get_fs_type "$(get_maj_min "$dev")"
    fi
done

export initdir dracutbasedir \
    dracutmodules force_add_dracutmodules add_dracutmodules omit_dracutmodules \
    prefer_dracutmodules mods_to_load \
    fw_dir drivers_dir debug no_kernel kernel_only \
    omit_drivers mdadmconf lvmconf root_devs \
    use_fstab fstab_lines libdirs fscks nofscks ro_mnt \
    stdloglvl sysloglvl fileloglvl kmsgloglvl logfile \
    host_fs_types host_devs user_devs swap_devs sshkey add_fstab \
    DRACUT_VERSION \
    prefix filesystems drivers \
    hostonly_cmdline loginstall \
    squashdir squash_compress

if [[ $printconfig ]]; then
    for v in add_dracutmodules \
        add_fstab \
        debug \
        dracutmodules \
        drivers \
        fileloglvl \
        filesystems \
        force_add_dracutmodules \
        fscks \
        fw_dir \
        hostonly_cmdline \
        initrdname \
        kernel_only \
        kmsgloglvl \
        libdirs \
        logfile \
        loginstall \
        lvmconf \
        mdadmconf \
        no_kernel \
        nofscks \
        omit_dracutmodules \
        omit_drivers \
        prefer_dracutmodules \
        prefix \
        ro_mnt \
        squash_compress \
        sshkey \
        uefi \
        use_fstab; do
        if [[ -n ${!v} ]]; then
            echo "dracutconfig: $v=${!v}"
        fi
    done

    exit 0
fi

mods_to_load=""
# check all our modules to see if they should be sourced.
# This builds a list of modules that we will install next.
for_each_module_dir check_module
for_each_module_dir check_mount

dracut_module_included "fips" && export DRACUT_FIPS_MODE=1

do_print_cmdline() {
    local -A _mods_to_print
    for i in $modules_loaded $mods_to_load; do
        _mods_to_print[$i]=1
    done

    # source our modules.
    for moddir in "$dracutbasedir/modules.d"/[0-9][0-9]*; do
        _d_mod=${moddir##*/}
        _d_mod=${_d_mod#[0-9][0-9]}
        [[ ${_mods_to_print[$_d_mod]} ]] || continue
        module_cmdline "$_d_mod" "$moddir"
    done
    unset moddir
}

if [[ $print_cmdline ]]; then
    do_print_cmdline
    printf "\n"
    exit 0
fi

create_directories() {
    local prefix="$1"
    shift
    for d in "$@"; do
        d=${d#/}
        [[ -e "${initdir}${prefix}/$d" ]] && continue
        if [ -L "${dracutsysrootdir-}/$d" ]; then
            inst_symlink "/$d" "${prefix}/$d"
        else
            # shellcheck disable=SC2174
            mkdir -m 0755 -p "${initdir}${prefix}/$d"
        fi
    done
}

# disable xattr when creating cpio, but do not change the default for squashfs/erofs
if ! dracut_module_included "squash-lib"; then
    export DRACUT_NO_XATTR="${DRACUT_NO_XATTR:=1}"
fi

if [[ $EUID == "0" ]] && ! [[ ${DRACUT_NO_XATTR-} ]]; then
    export DRACUT_CP="cp --reflink=auto --preserve=xattr -dfrp"
else
    export DRACUT_CP="cp --reflink=auto -dfrp"
fi

if ! [[ $print_cmdline ]] && ! [[ $printconfig ]]; then
    inst "$DRACUT_TESTBIN"
    if ! $DRACUT_INSTALL ${initdir:+-D "$initdir"} ${dracutsysrootdir:+-r "$dracutsysrootdir"} -R "$DRACUT_TESTBIN" &> /dev/null; then
        unset DRACUT_RESOLVE_LAZY
    fi
    rm -fr -- "${initdir:?}"/*
fi

# Create some directory structure first
# shellcheck disable=SC2174
[[ $prefix ]] && mkdir -m 0755 -p "${initdir}${prefix}"

# shellcheck disable=SC2174
[[ -L ${dracutsysrootdir-}/lib ]] || mkdir -m 0755 -p "${initdir}${prefix}/lib"
[[ $prefix ]] && ln -sfn "${prefix#/}/lib" "$initdir/lib"

if [[ $prefix ]]; then
    for d in bin etc lib sbin tmp usr var $libdirs; do
        d=${d#/}
        [[ $d == */* ]] && continue
        ln -sfn "${prefix#/}/${d#/}" "$initdir/$d"
    done
fi

if [[ $kernel_only != yes ]]; then
    # shellcheck disable=SC2086
    create_directories "$prefix" usr usr/bin usr/sbin bin etc lib sbin tmp var var/tmp $libdirs
    create_directories "" dev proc sys sysroot root run
    ln -sfn ../run "$initdir/var/run"
    ln -sfn ../run/lock "$initdir/var/lock"
else
    # shellcheck disable=SC2086
    create_directories "$prefix" lib $libdirs
fi

mkdir -p "${initdir}"/lib/dracut

if [[ $kernel_only != yes ]]; then
    mkdir -p "${initdir}/etc/cmdline.d"
    mkdir -m 0755 -p "${initdir}"/var/lib/dracut/hooks

    # FIXME: handle legacy item split
    # shellcheck disable=SC2068
    ((${#install_items[@]} > 0)) && inst_multiple ${install_items[@]}
    # shellcheck disable=SC2068
    ((${#install_optional_items[@]} > 0)) && inst_multiple -o ${install_optional_items[@]}

    for _d in $hookdirs; do
        # shellcheck disable=SC2174
        mkdir -m 0755 -p "${initdir}/var/lib/dracut/hooks/$_d"
    done
    if [[ $EUID == "0" ]] && ! [[ $DRACUT_NO_MKNOD ]]; then
        [[ -c ${initdir}/dev/null ]] || mknod "${initdir}"/dev/null c 1 3
        [[ -c ${initdir}/dev/kmsg ]] || mknod "${initdir}"/dev/kmsg c 1 11
        [[ -c ${initdir}/dev/console ]] || mknod "${initdir}"/dev/console c 5 1
        [[ -c ${initdir}/dev/random ]] || mknod "${initdir}"/dev/random c 1 8
        [[ -c ${initdir}/dev/urandom ]] || mknod "${initdir}"/dev/urandom c 1 9
    fi
fi

dracut_module_included "squash-lib" && mkdir -p "$squashdir"

_isize=0 #initramfs size
modules_loaded=" "
# Allow all modules to update the config. Do this before installing anything.
for moddir in "$dracutbasedir/modules.d"/[0-9][0-9]*; do
    _d_mod=${moddir##*/}
    _d_mod=${_d_mod#[0-9][0-9]}
    [[ $mods_to_load == *\ $_d_mod\ * ]] || continue
    module_config "$_d_mod" "$moddir"
done
# source our modules.
for moddir in "$dracutbasedir/modules.d"/[0-9][0-9]*; do
    _d_mod=${moddir##*/}
    _d_mod=${_d_mod#[0-9][0-9]}
    [[ $mods_to_load == *\ $_d_mod\ * ]] || continue
    if [[ $show_modules == yes ]]; then
        printf "%s\n" "$_d_mod"
    else
        dinfo "*** Including module: $_d_mod ***"
    fi
    if [[ $kernel_only == yes ]]; then
        module_installkernel "$_d_mod" "$moddir" || {
            dfatal "installkernel failed in module $_d_mod"
            exit 1
        }
    else
        module_install "$_d_mod" "$moddir"
        if [[ $no_kernel != yes ]]; then
            module_installkernel "$_d_mod" "$moddir" || {
                dfatal "installkernel failed in module $_d_mod"
                exit 1
            }
        fi
    fi
    mods_to_load=${mods_to_load// $_d_mod /}
    modules_loaded+="$_d_mod "

    #print the module install size
    if [ -n "$printsize" ]; then
        _isize_new=$(du -sk "${initdir}" | {
            read -r a _
            echo -n "$a"
        })
        _isize_delta=$((_isize_new - _isize))
        printf "%s\n" "$_d_mod install size: ${_isize_delta}k"
        _isize=$_isize_new
    fi
done
unset moddir

for i in $modules_loaded; do
    printf "%s\n" "$i" >> "$initdir"/lib/dracut/modules.txt
done

dinfo "*** Including modules done ***"

## final stuff that has to happen
if [[ $no_kernel != yes ]]; then
    if [[ $hostonly_mode == "strict" ]]; then
        cp "$DRACUT_KERNEL_MODALIASES" "$initdir"/lib/dracut/hostonly-kernel-modules.txt
    fi

    if [[ $drivers ]]; then
        # shellcheck disable=SC2086
        hostonly='' instmods $drivers
    fi

    if [[ -n ${add_drivers// /} ]]; then
        # shellcheck disable=SC2086
        hostonly='' instmods -c $add_drivers
    fi
    if [[ $force_drivers ]]; then
        # shellcheck disable=SC2086
        hostonly='' instmods -c $force_drivers
        if [[ $kernel_only != yes ]]; then
            {
                for mod in $force_drivers; do
                    echo "rd.driver.pre=$mod"
                done
            } > "$initdir"/etc/cmdline.d/20-force_drivers.conf
        fi
    fi
    if [[ $filesystems ]]; then
        # shellcheck disable=SC2086
        hostonly='' instmods -c $filesystems
    fi

    dinfo "*** Installing kernel module dependencies ***"
    dracut_kernel_post
    dinfo "*** Installing kernel module dependencies done ***"

    if [[ $noimageifnotneeded == yes ]] && [[ ${hostonly-} ]]; then
        if [[ ! -f "$initdir/lib/dracut/need-initqueue" ]] \
            && [[ -f ${initdir}/lib/modules/$kernel/modules.dep && ! -s ${initdir}/lib/modules/$kernel/modules.dep ]]; then
            for i in "${initdir}"/etc/cmdline.d/*.conf; do
                # We need no initramfs image and do not generate one.
                [[ $i == "${initdir}/etc/cmdline.d/*.conf" ]] && exit 0
            done
        fi
    fi
fi

if [[ $kernel_only != yes ]]; then
    if [[ $kernel_cmdline ]] && [[ $uefi != yes ]]; then
        printf "%s\n" "$kernel_cmdline" >> "${initdir}/etc/cmdline.d/10-default.conf"
    fi

    for line in "${fstab_lines[@]}"; do
        read -r -a fstab_field <<< "$line"
        if [ -z "${fstab_field[1]}" ]; then
            # Determine device and mount options from current system
            mountpoint -q "${fstab_field[0]}" || derror "${fstab_field[0]} is not a mount point!"
            read -r -a fstab_field < <(findmnt --raw -n --target "${fstab_field[0]}" --output=source,target,fstype,options)
            dinfo "Line for ${fstab_field[1]}: ${fstab_field[*]}"
        else
            # Use default options
            [ -z "${fstab_field[3]}" ] && fstab_field[3]="defaults"
        fi

        # Default options for freq and passno
        [ -z "${fstab_field[4]}" ] && fstab_field[4]="0"
        [ -z "${fstab_field[5]}" ] && fstab_field[5]="2"

        strstr "${fstab_field[2]}" "nfs" && fstab_field[5]="0"
        echo "${fstab_field[@]}" >> "${initdir}/etc/fstab"
    done

    for f in $add_fstab; do
        cat "$f" >> "${initdir}/etc/fstab"
    done

    if [[ ${dracutsysrootdir-}$systemdutildir ]]; then
        if [[ -d ${initdir}/$systemdutildir ]]; then
            mkdir -p "${initdir}"/etc/conf.d
            {
                printf "%s\n" "systemdutildir=\"$systemdutildir\""
                printf "%s\n" "systemdsystemunitdir=\"$systemdsystemunitdir\""
                printf "%s\n" "systemdsystemconfdir=\"$systemdsystemconfdir\""
                printf "%s\n" "systemdnetworkconfdir=\"$systemdnetworkconfdir\""
            } > "${initdir}"/etc/conf.d/systemd.conf
        fi
    fi

    if [[ ${DRACUT_RESOLVE_LAZY-} ]] && [[ $DRACUT_INSTALL ]]; then
        dinfo "*** Resolving dependencies for executables and libraries ***"
        # shellcheck disable=SC2086
        find "$initdir" -type f \( -perm /0111 -or -name '*.so*' \) -not -name '*.ko*' -print0 \
            | xargs -r -0 $DRACUT_INSTALL ${initdir:+-D "$initdir"} ${dracutsysrootdir:+-r "$dracutsysrootdir"} -R ${DRACUT_FIPS_MODE:+-f} --
        # shellcheck disable=SC2181
        if (($? == 0)); then
            dinfo "*** Resolving dependencies for executables and libraries done ***"
        else
            dfatal "Resolving dependencies for executables and libraries failed"
            exit 1
        fi
    fi

    # Now we are done with lazy resolving, always install dependencies
    unset DRACUT_RESOLVE_LAZY
fi

for ((i = 0; i < ${#include_src[@]}; i++)); do
    src="${include_src[$i]}"
    target="${include_target[$i]}"
    if [[ $src && $target ]]; then
        if [[ -f $src ]]; then
            inst "$src" "$target"
        elif [[ -d $src ]]; then
            ddebug "Including directory: $src"
            destdir="${initdir}/${target}"
            mkdir -p "$destdir"
            # check for preexisting symlinks, so we can cope with the
            # symlinks to $prefix
            # Objectname is a file or a directory
            reset_dotglob="$(shopt -p dotglob)"
            shopt -q -s dotglob
            for objectname in "$src"/*; do
                [[ -e $objectname || -L $objectname ]] || continue
                if [[ -d $objectname ]] && [[ ! -L $objectname ]]; then
                    # objectname is a directory, let's compute the final directory name
                    object_destdir=${destdir}/${objectname#"$src"/}
                    if ! [[ -e $object_destdir ]]; then
                        # shellcheck disable=SC2174
                        mkdir -m 0755 -p "$object_destdir"
                        chmod "$(stat -c '%a' "$objectname")" "$object_destdir"
                    fi
                    $DRACUT_CP -t "$object_destdir" "${dracutsysrootdir-}$objectname"/.
                else
                    $DRACUT_CP -t "$destdir" "${dracutsysrootdir-}$objectname"
                fi
            done
            eval "$reset_dotglob"
        elif [[ -e $src ]]; then
            derror "$src is neither a directory nor a regular file"
        else
            derror "$src doesn't exist"
        fi
    fi
done

# strip binaries
if [[ $do_strip == yes ]]; then
    # Prefer strip from elfutils for package size
    declare strip_cmd
    strip_cmd="${STRIP-}"
    [ -z "$strip_cmd" ] && strip_cmd=$(command -v eu-strip)
    [ -z "$strip_cmd" ] && strip_cmd="strip"

    for p in "$strip_cmd" xargs find; do
        if ! type -P "$p" > /dev/null; then
            dinfo "Could not find '$p'. Not stripping the initramfs."
            do_strip=no
        fi
    done

    kstrip_args=(-g)
    if [[ $aggressive_strip == yes ]]; then
        # `eu-strip` and `strip` both strips all unneeded parts by default
        strip_args=(-p)
    else
        strip_args=(-g -p)
    fi
fi

# cleanup empty ldconfig_paths directories
for d in $(ldconfig_paths); do
    rmdir -p --ignore-fail-on-non-empty "$initdir/$d" > /dev/null 2>&1
done

# Takes a cpio file and optional pattern arguments
cpio_extract() {
    local file="$1"
    shift
    if [[ $CPIO == 3cpio ]]; then
        3cpio --extract "$file" -- "$@"
    else
        cpio --extract --file "$file" --quiet -- "$@"
    fi
}

if [[ $early_microcode == yes ]]; then
    dinfo "*** Generating early-microcode cpio image ***"
    ucode_dir=(amd-ucode intel-ucode)
    ucode_dest=(AuthenticAMD.bin GenuineIntel.bin)
    _dest_dir="$early_cpio_dir/d/kernel/x86/microcode"
    _dest_idx="0 1"
    mkdir -p "$_dest_dir"
    if [[ ${hostonly-} ]]; then
        [[ $(get_cpu_vendor) == "AMD" ]] && _dest_idx="0"
        [[ $(get_cpu_vendor) == "Intel" ]] && _dest_idx="1"
    fi
    for idx in $_dest_idx; do
        _fw=${ucode_dir[$idx]}
        for _fwdir in $fw_dir; do
            if [[ -d $_fwdir && -d $_fwdir/$_fw ]]; then
                _src="*"
                dinfo "*** Constructing ${ucode_dest[$idx]} ***"
                if [[ ${hostonly-} ]]; then
                    _src=$(get_ucode_file)
                    [[ $_src ]] || break
                    if [[ -r "$_fwdir/$_fw/${_src}.early" ]]; then
                        _src="${_src}.early"
                    elif [[ -r "$_fwdir/$_fw/${_src}.initramfs" ]]; then
                        _src="${_src}.initramfs"
                    else
                        [[ -r $_fwdir/$_fw/$_src ]] || break
                    fi
                fi

                for i in $_fwdir/$_fw/$_src; do
                    [ -e "$i" ] && break
                    break 2
                done
                for i in $_fwdir/$_fw/$_src; do
                    [[ -e $i ]] || continue
                    # skip README{.xz,.zst,...}
                    str_starts "$i" "$_fwdir/$_fw/README" && continue
                    # skip gpg files
                    str_ends "$i" ".asc" && continue
                    cat "$i" >> "$_dest_dir/${ucode_dest[$idx]}"
                done
                create_early_cpio="yes"
            fi
        done
        if [[ ! -e "$_dest_dir/${ucode_dest[$idx]}" ]]; then
            if cd "$early_cpio_dir/d"; then
                for _ucodedir in "${early_microcode_image_dir[@]}"; do
                    for _ucodename in "${early_microcode_image_name[@]}"; do
                        [[ -e "$_ucodedir/$_ucodename" ]] \
                            && cpio_extract "$_ucodedir/$_ucodename" \
                                "kernel/x86/microcode/${ucode_dest[$idx]}"
                        if [[ -e "$_dest_dir/${ucode_dest[$idx]}" ]]; then
                            dinfo "*** Using microcode found in '$_ucodedir/$_ucodename' ***"
                            create_early_cpio="yes"
                            break 2
                        fi
                    done
                done
            fi
        fi
    done
fi

if [[ $acpi_override == yes ]] && [[ -d $acpi_table_dir ]]; then
    dinfo "*** Packaging ACPI tables to override BIOS provided ones ***"
    _dest_dir="$early_cpio_dir/d/kernel/firmware/acpi"
    mkdir -p "$_dest_dir"
    for table in "$acpi_table_dir"/*.aml; do
        dinfo "   Adding ACPI table: $table"
        $DRACUT_CP "$table" "$_dest_dir"
        create_early_cpio="yes"
    done
fi

dinfo "*** Store current command line parameters ***"
if ! (echo "$PARMS_TO_STORE" > "$initdir"/lib/dracut/build-parameter.txt); then
    dfatal "Could not store the current command line parameters"
    exit 1
fi

if [[ $hostonly_cmdline == "yes" ]]; then
    unset _stored_cmdline
    if [[ -d $initdir/etc/cmdline.d ]]; then
        dinfo "Stored kernel commandline:"
        for conf in "$initdir"/etc/cmdline.d/*.conf; do
            [ -e "$conf" ] || continue
            dinfo "$(< "$conf")"
            _stored_cmdline=1
        done
    fi
    if ! [[ $_stored_cmdline ]]; then
        dinfo "No dracut internal kernel commandline stored in the initramfs"
    fi
fi

if [[ $kernel_only != yes ]]; then
    # libpthread workaround: pthread_cancel wants to dlopen libgcc_s.so
    for _dir in $libdirs; do
        for _f in "${dracutsysrootdir-}$_dir/libpthread.so"*; do
            [[ -e $_f ]] || continue
            inst_libdir_file "libgcc_s.so*"
            break 2
        done
    done

    # FIPS workaround for Fedora/RHEL: libcrypto needs libssl when FIPS is enabled
    if [[ $DRACUT_FIPS_MODE ]]; then
        for _dir in $libdirs; do
            for _f in "${dracutsysrootdir-}$_dir/libcrypto.so"*; do
                [[ -e $_f ]] || continue
                inst_libdir_file "libssl.so*"
                break 2
            done
        done
    fi
fi

if [[ $kernel_only != yes ]]; then
    # make sure that library links are correct and up to date
    build_ld_cache
fi

if [[ $do_strip == yes ]] && ! [[ $DRACUT_FIPS_MODE ]]; then
    # stripping files negates (dedup) benefits of using reflink
    [[ -n $enhanced_cpio ]] && ddebug "strip is enabled alongside cpio reflink"
    dinfo "*** Stripping files ***"
    find "$initdir" -type f \
        -executable -not -path '*/lib/modules/*.ko*' -print0 \
        | xargs -r -0 "$strip_cmd" "${strip_args[@]}" 2> /dev/null

    # strip kernel modules, but do not touch signed modules
    find "$initdir" -type f -path '*/lib/modules/*.ko' -print0 \
        | while read -r -d $'\0' f || [ -n "$f" ]; do
            SIG=$(tail -c 28 "$f" | tr -d '\000')
            [[ $SIG == '~Module signature appended~' ]] || { printf "%s\000" "$f"; }
        done | xargs -r -0 "$strip_cmd" "${kstrip_args[@]}"
    dinfo "*** Stripping files done ***"
fi

if dracut_module_included "squash-lib"; then
    dinfo "*** Squashing the files inside the initramfs ***"
    DRACUT_SQUASH_POST_INST=1 module_install "squash-lib" || exit 1
    rm -rf "$squashdir"
    dinfo "*** Squashing the files inside the initramfs done ***"

    # Skip initramfs compress
    compress="cat"
fi

# remove items
for items in $remove_items; do
    if [[ /$items/ == */../* ]]; then
        derror "Refusing to remove '$items', '..' is not allowed."
        continue
    fi
    # shellcheck disable=SC2086
    rm -rf -- "${initdir:?}"/${items#/}
done

# protect existing output file against build errors
if [[ -e $outfile ]]; then
    outfile_final="$outfile"
    outfile="${outfile}.tmp"
fi

# Read list of files and echo them plus all leading directories.
# The same directories might be printed multiple times (even with sorted input)!
add_directories() {
    local last_dir parent path dir
    while IFS= read -r path; do
        dir="${path%/*}"
        parent="${dir}"
        while [ "$parent" != "$last_dir" ] && [ "$parent" != "." ]; do
            echo "$parent"
            parent="${parent%/*}"
        done
        last_dir="$dir"
        echo "$path"
    done
    if [ -n "$last_dir" ]; then
        echo "."
    fi
}

create_cpio_file_lists() {
    local rootdir="$1"
    local compressed_file_list="$2"
    local uncompressed_file_list="$3"

    (
        cd "$rootdir" || exit 1
        find . -type f \( -name '*.gz' -o -name '*.xz' -o -name '*.zst' \)
    ) | add_directories | LC_ALL=C sort -u > "$compressed_file_list"
    (
        cd "$rootdir" || exit 1
        find . \( ! -type d ! -name '*.gz' ! -name '*.xz' ! -name '*.zst' \) \
            -o \( ! -type d ! -type f \) -o \( -type d -empty \)
    ) | add_directories | LC_ALL=C sort -u > "$uncompressed_file_list"
}

if [[ $uefi == yes ]]; then
    readonly uefi_outdir="$DRACUT_TMPDIR/uefi"
    mkdir -p "$uefi_outdir"
fi

clamp_mtimes() {
    find "$@" -newermt "@${SOURCE_DATE_EPOCH?}" -print0 \
        | xargs -r -0 touch -h -m -c --date="@${SOURCE_DATE_EPOCH?}"
}

if [[ ${SOURCE_DATE_EPOCH-} ]] && [[ $CPIO != 3cpio ]]; then
    clamp_mtimes "$initdir"

    if [[ "$(cpio --help)" == *--reproducible* ]]; then
        CPIO_REPRODUCIBLE=1
    else
        dinfo "cpio does not support '--reproducible'. Resulting image will not be reproducible."
    fi
fi

# Hardlink is mtime-sensitive; do it after the above clamp.
if [[ $do_hardlink == yes ]] && command -v hardlink > /dev/null; then
    dinfo "*** Hardlinking files ***"
    hardlink "$initdir" 2>&1 | ddebug
    dinfo "*** Hardlinking files done ***"

    # Hardlink itself breaks mtimes on directories as we may have added/removed
    # dir entries. Fix those up.
    if [[ ${SOURCE_DATE_EPOCH-} ]] && [[ $CPIO != 3cpio ]]; then
        clamp_mtimes "$initdir" -type d
    fi
fi

dinfo "*** Creating image file '$outfile' ***"

[[ $EUID != 0 ]] && cpio_owner="0:0"

[[ $EUID == 0 ]] || owner_override="\t\t\t0\t0"
path_to_manifest() {
    local basedir="$1"
    local fullpath relpath
    while IFS= read -r path; do
        if [[ $path == "$basedir" ]] || [[ $path == . ]]; then
            relpath=.
            fullpath="$basedir"
        elif [[ $path =~ \./.* ]]; then
            relpath="${path#./}"
            fullpath="$basedir/$relpath"
        else
            relpath="${path#"$basedir"/}"
            fullpath="$path"
        fi
        printf "%s\t%s${owner_override-}\n" "${fullpath}" "${relpath}"
    done
}

if [[ $create_early_cpio == yes ]]; then
    echo 1 > "$early_cpio_dir/d/early_cpio"

    if [[ ${SOURCE_DATE_EPOCH-} ]] && [[ $CPIO != 3cpio ]]; then
        clamp_mtimes "$early_cpio_dir/d"
    fi

    # The microcode blob is _before_ the initramfs blob, not after
    if [[ -n $enhanced_cpio ]]; then
        if ! (
            umask 077
            cd "$early_cpio_dir/d"
            find . -print0 | sort -z \
                | $enhanced_cpio --null ${cpio_owner:+--owner "$cpio_owner"} \
                    --mtime 0 --data-align "$cpio_align" --truncate-existing \
                    "${DRACUT_TMPDIR}/initramfs.img"
        ); then
            dfatal "dracut-cpio: creation of $outfile failed"
            exit 1
        fi
    elif [[ $CPIO == 3cpio ]]; then
        echo "#cpio" >> "$manifest"
        find "$early_cpio_dir/d" | LANG=C sort | path_to_manifest "$early_cpio_dir/d" >> "$manifest"
    else
        if ! (
            umask 077
            cd "$early_cpio_dir/d"
            find . -print0 | sed -e 's,\./,,g' | sort -z \
                | cpio -o ${CPIO_REPRODUCIBLE:+--reproducible} --null \
                    ${cpio_owner:+-R "$cpio_owner"} -H newc --quiet > "${DRACUT_TMPDIR}/initramfs.img"
        ); then
            dfatal "Creation of $outfile failed"
            exit 1
        fi
    fi
fi

if [[ $compress && $compress != cat ]]; then
    if ! command -v "${compress%% *}" &> /dev/null; then
        derror "Cannot execute compression command '$compress', falling back to default"
        compress=
    elif ! check_kernel_compress_support "${compress%% *}"; then
        derror "The target kernel does not support '$compress', falling back to default"
        compress=
    fi
fi

if ! [[ $compress ]]; then
    # check all known compressors, if none specified
    for i in $DRACUT_COMPRESS_ZSTD $DRACUT_COMPRESS_PIGZ $DRACUT_COMPRESS_GZIP $DRACUT_COMPRESS_LZ4 $DRACUT_COMPRESS_LZOP $DRACUT_COMPRESS_LZMA $DRACUT_COMPRESS_XZ $DRACUT_COMPRESS_LBZIP2 $DRACUT_COMPRESS_BZIP2 $DRACUT_COMPRESS_CAT; do
        command -v "$i" &> /dev/null || continue
        check_kernel_compress_support "$i" || continue
        compress="$i"
        break
    done
    if [[ $compress == cat ]]; then
        dwarn "No compression tool available. Initramfs image is going to be big."
    else
        dinfo "Using auto-determined compression method '$compress'"
    fi
fi

# choose the right arguments for the compressor
case $compress in
    bzip2 | lbzip2)
        if [[ $compress == lbzip2 ]] || command -v "$DRACUT_COMPRESS_LBZIP2" &> /dev/null; then
            compress="$DRACUT_COMPRESS_LBZIP2 -${compress_level_bzip2-9}"
        else
            compress="$DRACUT_COMPRESS_BZIP2 -${compress_level_bzip2-9}"
        fi
        compress_3cpio="bzip2 -${compress_level_bzip2-9}"
        ;;
    lzma)
        compress="$DRACUT_COMPRESS_LZMA -${compress_level_lzma-9} -T0"
        compress_3cpio="lzma -${compress_level_lzma-9}"
        ;;
    xz)
        compress="${DRACUT_COMPRESS_XZ}${compress_level_xz:+" -${compress_level_xz}"} --check=crc32 --lzma2=dict=1MiB -T0"
        compress_3cpio="xz${compress_level_xz:+" -${compress_level_xz}"}"
        ;;
    gzip | pigz)
        if [[ $compress == pigz ]] || command -v "$DRACUT_COMPRESS_PIGZ" &> /dev/null; then
            compress="$DRACUT_COMPRESS_PIGZ -${compress_level_gzip-9} -n -T -R"
        elif command -v gzip &> /dev/null && $DRACUT_COMPRESS_GZIP --help 2>&1 | grep -q rsyncable; then
            compress="$DRACUT_COMPRESS_GZIP -n -${compress_level_gzip-9} --rsyncable"
        else
            compress="$DRACUT_COMPRESS_GZIP -n -${compress_level_gzip-9}"
        fi
        compress_3cpio="gzip -${compress_level_gzip-9}"
        ;;
    lzo | lzop)
        compress="$DRACUT_COMPRESS_LZOP -${compress_level_lzop-9}"
        compress_3cpio="lzop -${compress_level_lzop-9}"
        ;;
    lz4)
        compress="$DRACUT_COMPRESS_LZ4 -l -${compress_level_lz4-9}"
        compress_3cpio="lz4 -${compress_level_lz4-9}"
        ;;
    zstd)
        compress="$DRACUT_COMPRESS_ZSTD -${compress_level_zstd-15} -q -T0"
        compress_3cpio="zstd -${compress_level_zstd-15}"
        ;;
    cat)
        compress_3cpio=
        ;;
esac

if [[ $CPIO == 3cpio ]] && ! [[ -v compress_3cpio ]]; then
    case "${compress%% *}" in
        "$DRACUT_COMPRESS_LBZIP2" | "$DRACUT_COMPRESS_BZIP2" | lbzip2 | bzip2 | */lbzip2 | */bzip2)
            compress_3cpio="bzip2 -${compress_level_bzip2-9}"
            ;;
        "$DRACUT_COMPRESS_LZMA" | lzma | */lzma)
            compress_3cpio="lzma -${compress_level_lzma-9}"
            ;;
        "$DRACUT_COMPRESS_XZ" | xz | */xz)
            compress_3cpio="xz${compress_level_xz:+" -${compress_level_xz}"}"
            ;;
        "$DRACUT_COMPRESS_PIGZ" | "$DRACUT_COMPRESS_GZIP" | pigz | gzip | */pigz | */gzip)
            compress_3cpio="gzip -${compress_level_gzip-9}"
            ;;
        "$DRACUT_COMPRESS_LZOP" | lzop | */lzop)
            compress_3cpio="lzop -${compress_level_lzop-9}"
            ;;
        "$DRACUT_COMPRESS_ZSTD" | zstd | */zstd)
            compress_3cpio="zstd -${compress_level_zstd-15}"
            ;;
        "$DRACUT_COMPRESS_LZ4" | lz4 | */lz4)
            compress_3cpio="lz4 -${compress_level_lz4-9}"
            ;;
        "$DRACUT_COMPRESS_CAT" | cat | */cat)
            compress_3cpio=
            ;;
        *)
            derror "custom compressor '${compress}' not supported with 3cpio"
            exit 1
            ;;
    esac
    dwarn "custom compressor '${compress}' mapped to 3cpio config '${compress_3cpio}'"
fi

create_cpio_with_dracut_cpio() {
    if [[ $compress == "cat" ]]; then
        # dracut-cpio appends by default, so any ucode remains
        cpio_outfile="${DRACUT_TMPDIR}/initramfs.img"
    else
        ddebug "$compress compression enabled alongside cpio reflink"
        # dracut-cpio doesn't output to stdout, so stage for compression
        cpio_outfile="${DRACUT_TMPDIR}/initramfs.img.uncompressed"
    fi

    if [ -s "$COMPRESSED_FILE_LIST" ]; then
        if ! (
            umask 077
            cd "$initdir"
            $enhanced_cpio ${cpio_owner:+--owner "$cpio_owner"} --mtime 0 --data-align \
                "$cpio_align" "${DRACUT_TMPDIR}/initramfs.img" < "$COMPRESSED_FILE_LIST"
        ); then
            dfatal "dracut-cpio: creation of $outfile failed"
            exit 1
        fi
    fi

    if ! (
        umask 077
        cd "$initdir"
        $enhanced_cpio ${cpio_owner:+--owner "$cpio_owner"} --mtime 0 --data-align \
            "$cpio_align" "$cpio_outfile" < "$UNCOMPRESSED_FILE_LIST" || exit 1
        [[ $compress == "cat" ]] && exit 0
        $compress < "$cpio_outfile" >> "${DRACUT_TMPDIR}/initramfs.img" \
            && rm "$cpio_outfile"
    ); then
        dfatal "dracut-cpio: creation of $outfile failed"
        exit 1
    fi
    unset cpio_outfile
}

create_cpio_with_3cpio() {
    if [ -s "$COMPRESSED_FILE_LIST" ]; then
        echo "#cpio" >> "$manifest"
        path_to_manifest "$initdir" < "$COMPRESSED_FILE_LIST" >> "$manifest"
    fi
    if [[ -z $compress_3cpio ]]; then
        echo "#cpio" >> "$manifest"
    else
        echo "#cpio: $compress_3cpio" >> "$manifest"
    fi
    path_to_manifest "$initdir" < "$UNCOMPRESSED_FILE_LIST" >> "$manifest"
    if ! 3cpio --create ${cpio_align:+--data-align="${cpio_align}"} "${DRACUT_TMPDIR}/initramfs.img" < "$manifest"; then
        dfatal "Creation of $outfile failed"
        exit 1
    fi
}

create_cpio_with_cpio() {
    if [ -s "$COMPRESSED_FILE_LIST" ]; then
        if ! (
            umask 077
            cd "$initdir"
            cpio -o ${CPIO_REPRODUCIBLE:+--reproducible} ${cpio_owner:+-R "$cpio_owner"} -H newc --quiet \
                < "$COMPRESSED_FILE_LIST" >> "${DRACUT_TMPDIR}/initramfs.img"
        ); then
            dfatal "Creation of $outfile failed"
            exit 1
        fi
    fi

    if ! (
        umask 077
        cd "$initdir"
        cpio -o ${CPIO_REPRODUCIBLE:+--reproducible} ${cpio_owner:+-R "$cpio_owner"} -H newc --quiet \
            < "$UNCOMPRESSED_FILE_LIST" | $compress >> "${DRACUT_TMPDIR}/initramfs.img"
    ); then
        dfatal "Creation of $outfile failed"
        exit 1
    fi
}

COMPRESSED_FILE_LIST="$DRACUT_TMPDIR/compressed_files.txt"
UNCOMPRESSED_FILE_LIST="$DRACUT_TMPDIR/uncompressed_files.txt"
create_cpio_file_lists "$initdir" "$COMPRESSED_FILE_LIST" "$UNCOMPRESSED_FILE_LIST"

if [[ -n $enhanced_cpio ]]; then
    create_cpio_with_dracut_cpio
elif [[ $CPIO == 3cpio ]]; then
    create_cpio_with_3cpio
else
    create_cpio_with_cpio
fi

if ((maxloglvl >= 5)) && ((verbosity_mod_l >= 0)); then
    if [[ $allowlocal ]]; then
        "$dracutbasedir/lsinitrd.sh" "${DRACUT_TMPDIR}/initramfs.img" | ddebug
    else
        lsinitrd "${DRACUT_TMPDIR}/initramfs.img" | ddebug
    fi
fi

umask 077

SBAT_DEFAULT="sbat,1,SBAT Version,sbat,1,https://github.com/rhboot/shim/blob/main/SBAT.md"
sbat_out=$uefi_outdir/uki.sbat

clean_sbat_string() {
    local inp=$1
    local temp=$uefi_outdir/temp.sbat
    sed "/${SBAT_DEFAULT//\//\\/}/d" "$inp" > "$temp"
    [[ -s $temp ]] && cat "$temp" >> "$sbat_out"
    rm "$temp"
}

get_sbat_string() {
    local inp=$1
    local out=$uefi_outdir/$2
    "${OBJCOPY:-objcopy}" -O binary --only-section=.sbat "$inp" "$out"
    sed -i 's/\x00*$//' "$out"
    clean_sbat_string "$out"
}

get_pcr_banks() {
    if [[ ! -d /sys/class/tpm/"${1}" ]]; then
        return 1
    fi
    local algo
    for algo in /sys/class/tpm/"${1}"/pcr-*; do
        algo=${algo##*/}
        echo "${algo#*-}"
    done
}

if [[ $uefi == yes ]]; then
    if [[ $kernel_cmdline ]]; then
        echo -n "$kernel_cmdline" > "$uefi_outdir/cmdline.txt"
    elif [[ $hostonly_cmdline == yes ]]; then
        if [ -d "$initdir/etc/cmdline.d" ]; then
            for conf in "$initdir"/etc/cmdline.d/*.conf; do
                [ -e "$conf" ] || continue
                printf "%s " "$(< "$conf")" >> "$uefi_outdir/cmdline.txt"
            done
        elif [ -e "/proc/cmdline" ]; then
            printf "%s " "$(< "/proc/cmdline")" > "$uefi_outdir/cmdline.txt"
        fi
    fi

    offs=$(($("${OBJDUMP:-objdump}" -h "$uefi_stub" 2> /dev/null | awk 'NF==7 {size=$3;
                offset=$4} END {print "16#"size" + 16#"offset}')))
    if [[ $offs -eq 0 ]]; then
        dfatal "Failed to get the size of $uefi_stub to create UEFI image file"
        exit 1
    fi
    align=$(pe_get_section_align "$uefi_stub")
    if [[ $? -eq 1 ]]; then
        dfatal "Failed to get the SectionAlignment of the stub PE header to create the UEFI image file"
        exit 1
    fi
    offs=$((offs + "$align" - offs % "$align"))
    [[ -s ${dracutsysrootdir-}/usr/lib/os-release ]] && uefi_osrelease="${dracutsysrootdir-}/usr/lib/os-release"
    [[ -s ${dracutsysrootdir-}/etc/os-release ]] && uefi_osrelease="${dracutsysrootdir-}/etc/os-release"
    [[ -s $uefi_osrelease ]] \
        && uefi_osrelease_offs=${offs} \
        && offs=$((offs + $(stat -Lc%s "$uefi_osrelease"))) \
        && offs=$((offs + "$align" - offs % "$align"))

    if [[ $kernel_cmdline ]] || [[ $hostonly_cmdline == yes && -e "${uefi_outdir}/cmdline.txt" ]]; then
        echo -ne "\x00" >> "$uefi_outdir/cmdline.txt"
        dinfo "Using UEFI kernel cmdline:"
        dinfo "$(tr -d '\000' < "$uefi_outdir/cmdline.txt")"
        uefi_cmdline="${uefi_outdir}/cmdline.txt"
        uefi_cmdline_offs=${offs}
        offs=$((offs + $(stat -Lc%s "$uefi_cmdline")))
        offs=$((offs + "$align" - offs % "$align"))
    else
        unset uefi_cmdline
    fi

    if [[ -s ${dracutsysrootdir-}${uefi_splash_image} ]]; then
        uefi_splash_image="${dracutsysrootdir-}${uefi_splash_image}"
        uefi_splash_offs=${offs}
        offs=$((offs + $(stat -Lc%s "$uefi_splash_image")))
        offs=$((offs + "$align" - offs % "$align"))
    else
        unset uefi_splash_image
    fi

    echo "$SBAT_DEFAULT" > "$sbat_out"
    if [[ -n $sbat ]]; then
        echo "$sbat" | sed "/${SBAT_DEFAULT//\//\\/}/d" >> "$sbat_out"
    fi
    get_sbat_string "$kernel_image" kernel.sbat
    get_sbat_string "$uefi_stub" stub.sbat

    uefi_sbat_offs="${offs}"
    offs=$((offs + $(stat -Lc%s "$sbat_out")))
    offs=$((offs + "$align" - offs % "$align"))
    uefi_linux_offs="${offs}"
    offs=$((offs + $(stat -Lc%s "$kernel_image")))
    offs=$((offs + "$align" - offs % "$align"))
    uefi_initrd_offs="${offs}"
    offs=$((offs + $(stat -Lc%s "${DRACUT_TMPDIR}/initramfs.img")))
    offs=$((offs + "$align" - offs % "$align"))

    if ((${#uefi_pcr_public_keys[@]})); then
        pcrpkey="${uefi_pcr_public_keys[0]}"
    elif ((${#uefi_pcr_certs[@]})); then
        dinfo "*** Extracting public key from certificate ***"
        # shellcheck disable=SC2206
        keyutil_args=(
            extract-public
            ${uefi_pcr_certs[0]:+--certificate "${uefi_pcr_certs[0]}"}
            ${uefi_cert_provider:+--certificate-source "provider:${uefi_cert_provider}"}
        )
    elif ((${#uefi_pcr_private_keys[@]})); then
        dinfo "*** Extracting public key from private key ***"
        # shellcheck disable=SC2206
        keyutil_args=(
            extract-public
            ${uefi_pcr_private_keys[0]:+--private-key "${uefi_pcr_private_keys[0]}"}
            ${uefi_signing_provider:+--private-key-source "provider:${uefi_signing_provider}"}
            ${uefi_signing_engine:+--private-key-source "engine:${uefi_signing_engine}"}
        )

        if [[ -n $uefi_signing_engine || -n $uefi_signing_provider ]]; then
            keyutil_args+=(
                ${uefi_pcr_certs[0]:+--certificate "${uefi_pcr_certs[0]}"}
                ${uefi_cert_provider:+--certificate-source "provider:${uefi_cert_provider}"}
            )
        fi
    fi

    if ((${#keyutil_args[@]})); then
        systemd_keyutil=$(command -v systemd-keyutil)
        if [[ -z $systemd_keyutil ]]; then
            systemd_keyutil="${dracutsysrootdir-}${systemdutildir}/systemd-keyutil"
        fi

        pcrpkey="$uefi_outdir/pcrpkey.pem"
        if ! $systemd_keyutil "${keyutil_args[@]}" > "$pcrpkey"; then
            dfatal "Failed to extract public key."
            exit 1
        fi
        dinfo "*** Public key extraction done ***"
    fi

    if [[ -n $pcrpkey ]]; then
        uefi_pcrpkey_offs=${offs}
        offs=$((offs + $(stat -Lc%s "$pcrpkey")))
        offs=$((offs + "$align" - offs % "$align"))
    fi

    if { ! command -v ukify &> /dev/null || [[ $ukify == "no" ]]; } && ((${#uefi_pcr_private_keys[@]})); then
        dinfo "*** Computing systemd-measure TPM2 PCR 11 signature ***"

        systemd_measure=$(command -v systemd-measure)
        if [[ -z $systemd_measure ]]; then
            systemd_measure="${dracutsysrootdir-}${systemdutildir}/systemd-measure"
        fi

        base_measure_parameters=(
            sign
            --linux "$kernel_image"
            --initrd "${DRACUT_TMPDIR}/initramfs.img"
            --sbat "$sbat_out"
            ${uefi_osrelease:+--osrel "$uefi_osrelease"}
            ${uefi_cmdline:+--cmdline "$uefi_cmdline"}
            ${uefi_splash_image:+--splash "$uefi_splash_image"}
            --pcrpkey "$pcrpkey"
        )

        # TODO: add feature to change TPM device, when systemd-measure actually implements its '--tpm2-device' option
        if [[ -z $uefi_pcr_banks ]]; then
            mapfile -t tmp_banks < <(get_pcr_banks "tpm0")
            for bank in "${tmp_banks[@]}"; do
                base_measure_parameters+=(--bank "${bank}")
            done
        else
            for bank in ${uefi_pcr_banks//,/ }; do
                base_measure_parameters+=(--bank "${bank}")
            done
        fi

        uefi_pcr_signature="${uefi_outdir}/tpm2-pcr-signature.json"

        for ((i = 0; i < ${#uefi_pcr_private_keys[@]}; i++)); do
            extra_measure_parameters=(
                --private-key="${uefi_pcr_private_keys[i]}"
                ${uefi_signing_provider:+--private-key-source "provider:${uefi_signing_provider}"}
                ${uefi_signing_engine:+--private-key-source "engine:${uefi_signing_engine}"}
                ${uefi_pcr_certs[i]:+--certificate "${uefi_pcr_certs[i]}"}
                ${uefi_cert_provider:+--certificate-source "provider:${uefi_cert_provider}"}
                ${uefi_pcr_public_keys[i]:+--public-key "${uefi_pcr_public_keys[i]}"}
                ${uefi_pcr_policyrefs[i]+--policyref "${uefi_pcr_policyrefs[i]}"}
            )

            for phase_path in ${uefi_pcr_policies[i]//,/ }; do
                extra_measure_parameters+=(--phase "${phase_path}")
            done

            # workaround, as systemd-measure fails if --append argument and ouput redirection share the same file
            if [[ -s $uefi_pcr_signature ]]; then
                mv "${uefi_pcr_signature}" "${uefi_pcr_signature}.bak"
                extra_measure_parameters+=(--append "${uefi_pcr_signature}.bak")
            fi

            if ((maxloglvl >= 5)) && ((verbosity_mod_l >= 0)); then
                ddebug "${systemd_measure} ${base_measure_parameters[*]} ${extra_measure_parameters[*]} > ${uefi_pcr_signature}"
            fi

            if ! $systemd_measure "${base_measure_parameters[@]}" "${extra_measure_parameters[@]}" > "${uefi_pcr_signature}"; then
                dfatal "Failed to produce PCR 11 signature."
                exit 1
            fi
        done

        if [[ -n $uefi_pcr_initrd_policy ]]; then
            dinfo "*** Producing additional PCR 11 signature with initrd policy reference ***"

            mv "${uefi_pcr_signature}" "${uefi_pcr_signature}.bak"
            extra_measure_parameters=(
                --phase enter-initrd
                --policyref initrd
                --append "${uefi_pcr_signature}.bak"
                --private-key "${uefi_pcr_private_keys[0]}"
                ${uefi_signing_provider:+--private-key-source "provider:${uefi_signing_provider}"}
                ${uefi_signing_engine:+--private-key-source "engine:${uefi_signing_engine}"}
                ${uefi_pcr_certs[0]:+--certificate "${uefi_pcr_certs[0]}"}
                ${uefi_cert_provider:+--certificate-source "provider:${uefi_cert_provider}"}
                ${uefi_pcr_public_keys[0]:+--public-key "${uefi_pcr_public_keys[0]}"}
            )
            if ((maxloglvl >= 5)) && ((verbosity_mod_l >= 0)); then
                ddebug "${systemd_measure} ${base_measure_parameters[*]} ${extra_measure_parameters[*]} > ${uefi_pcr_signature}"
            fi

            if ! $systemd_measure "${base_measure_parameters[@]}" "${extra_measure_parameters[@]}" > "${uefi_pcr_signature}"; then
                dfatal "Failed to produce PCR 11 signature with initrd policy reference."
                exit 1
            fi
        fi

        if ((maxloglvl >= 5)) && ((verbosity_mod_l >= 0)); then
            cat "${uefi_pcr_signature}" | ddebug
        fi

        uefi_pcrpsig_offs=${offs}
    fi

    base_image=$(pe_get_image_base "$uefi_stub")
    if [[ $? -eq 1 ]]; then
        dfatal "Failed to get ImageBase data of $uefi_stub to create UEFI image file"
        exit 1
    fi

    tmp_uefi_stub=$uefi_outdir/elf.stub
    cp "$uefi_stub" "$tmp_uefi_stub"
    "${OBJCOPY:-objcopy}" --remove-section .sbat "$tmp_uefi_stub" &> /dev/null

    if command -v ukify &> /dev/null && [[ $ukify != 'no' ]]; then
        dinfo "*** Using ukify to create UKI ***"
        # ukify extracts SBAT from the stub and kernel PE files on its own,
        # so only pass user-supplied SBAT entries here to avoid duplication.
        ukify_sbat=""
        if [[ -n $sbat ]]; then
            ukify_sbat=$uefi_outdir/ukify_user.sbat
            echo "$SBAT_DEFAULT" > "$ukify_sbat"
            echo "$sbat" | sed "/${SBAT_DEFAULT//\//\\/}/d" >> "$ukify_sbat"
        fi

        if ((${#uefi_pcr_private_keys[@]})) && [[ -z $uefi_pcr_banks ]]; then
            mapfile -t tmp_banks < <(get_pcr_banks "tpm0")
            uefi_pcr_banks=$(
                IFS=,
                echo "${tmp_banks[*]}"
            )
        fi

        base_ukify_parameters=(
            build
            --linux "$kernel_image"
            --initrd "${DRACUT_TMPDIR}/initramfs.img"
            --uname "$kernel"
            ${uefi_cmdline:+--cmdline @"$uefi_cmdline"}
            ${uefi_osrelease:+--os-release @"$uefi_osrelease"}
            ${uefi_splash_image:+--splash "$uefi_splash_image"}
            --stub "$uefi_stub"
            ${ukify_sbat:+--sbat @"$ukify_sbat"}
            ${uefi_signing_engine:+--signing-engine "$uefi_signing_engine"}
            ${uefi_signing_provider:+--signing-provider "$uefi_signing_provider"}
            ${uefi_secureboot_key:+--secureboot-private-key "$uefi_secureboot_key"}
            ${uefi_secureboot_cert:+--secureboot-certificate "$uefi_secureboot_cert"}
            ${uefi_secureboot_cert_name:+--secureboot-certificate-name "$uefi_secureboot_cert_name"}
            ${uefi_secureboot_cert_dir:+--secureboot-certificate-dir "$uefi_secureboot_cert_dir"}
            ${uefi_secureboot_tool:+--signtool "$uefi_secureboot_tool" --sign-kernel}
            ${uefi_cert_provider:+--certificate-provider "$uefi_cert_provider"}
            ${pcrpkey:+--pcrpkey "${pcrpkey}"}
            ${uefi_pcr_initrd_policy:+--sign-initrd-pcrs}
            ${uefi_pcr_banks:+--pcr-banks "${uefi_pcr_banks}"}
            --output "${uefi_outdir}/linux.efi"
        )

        extra_ukify_parameters=()
        for ((i = 0; i < ${#uefi_pcr_private_keys[@]}; i++)); do
            extra_ukify_parameters+=(
                ${uefi_pcr_private_keys[i]:+--pcr-private-key "${uefi_pcr_private_keys[i]}"}
                ${uefi_pcr_public_keys[i]:+--pcr-public-key "${uefi_pcr_public_keys[i]}"}
                ${uefi_pcr_certs[i]:+--pcr-certificate "${uefi_pcr_certs[i]}"}
                ${uefi_pcr_policies[i]:+--phases "${uefi_pcr_policies[i]}"}
                ${uefi_pcr_policyrefs[i]+--policyref "${uefi_pcr_policyrefs[i]}"}
            )
        done

        if ukify "${base_ukify_parameters[@]}" "${extra_ukify_parameters[@]}"; then
            if cp --reflink=auto "${uefi_outdir}/linux.efi" "$outfile"; then
                dinfo "*** Creating UEFI image file '$outfile' done ***"
            else
                rm -f -- "$outfile"
                dfatal "Creation of $outfile failed"
                exit 1
            fi
        else
            rm -f -- "$outfile"
            dfatal "*** Creating UEFI image file '$outfile' failed ***"
            exit 1
        fi
    else
        if "${OBJCOPY:-objcopy}" \
            ${SOURCE_DATE_EPOCH:+--enable-deterministic-archives --preserve-dates} \
            ${uefi_osrelease:+--add-section .osrel="$uefi_osrelease" --change-section-vma .osrel=$(printf 0x%x "$uefi_osrelease_offs")} \
            ${uefi_cmdline:+--add-section .cmdline="$uefi_cmdline" --change-section-vma .cmdline=$(printf 0x%x "$uefi_cmdline_offs")} \
            ${uefi_splash_image:+--add-section .splash="$uefi_splash_image" --change-section-vma .splash=$(printf 0x%x "$uefi_splash_offs")} \
            --add-section .sbat="$sbat_out" --change-section-vma .sbat="$(printf 0x%x "$uefi_sbat_offs")" \
            --add-section .linux="$kernel_image" --change-section-vma .linux="$(printf 0x%x "$uefi_linux_offs")" \
            --add-section .initrd="${DRACUT_TMPDIR}/initramfs.img" --change-section-vma .initrd="$(printf 0x%x "$uefi_initrd_offs")" \
            ${pcrpkey:+--add-section .pcrpkey="$pcrpkey" --change-section-vma .pcrpkey=$(printf 0x%x "$uefi_pcrpkey_offs")} \
            ${uefi_pcr_signature:+--add-section .pcrsig="$uefi_pcr_signature" --change-section-vma .pcrsig=$(printf 0x%x "$uefi_pcrpsig_offs")} \
            --image-base="$(printf 0x%x "$base_image")" \
            "$tmp_uefi_stub" "${uefi_outdir}/linux.efi"; then
            if [[ -n ${uefi_secureboot_key} && -n ${uefi_secureboot_cert} ]] \
                || [[ $uefi_secureboot_cert_name ]]; then
                dinfo "*** Creating signed UEFI image file '$outfile' done ***"
                case $uefi_secureboot_tool in
                    sbsign)
                        if sbsign \
                            ${uefi_signing_engine:+--engine "$uefi_signing_engine"} \
                            --key "${uefi_secureboot_key}" \
                            --cert "${uefi_secureboot_cert}" \
                            --output "$outfile" "${uefi_outdir}/linux.efi" \
                            && sbverify --cert "${uefi_secureboot_cert}" "$outfile" > /dev/null 2>&1; then
                            _signed=true
                        fi
                        ;;
                    systemd-sbsign)
                        systemd_sbsign=$(command -v systemd-sbsign)
                        if [[ -z $systemd_sbsign ]]; then
                            systemd_sbsign="${dracutsysrootdir-}${systemdutildir}/systemd-sbsign"
                        fi

                        # no verification done as systemd-sbsign does not yet support that
                        if $systemd_sbsign \
                            sign \
                            --private-key "$uefi_secureboot_key" \
                            --certificate "$uefi_secureboot_cert" \
                            ${uefi_cert_provider:+--certificate-source "provider:${uefi_cert_provider}"} \
                            ${uefi_signing_engine:+--private-key-source "engine:${uefi_signing_engine}"} \
                            ${uefi_signing_provider:+--private-key-source "provider:${uefi_signing_provider}"} \
                            "${uefi_outdir}/linux.efi" \
                            --output "$outfile"; then
                            _signed=true
                        fi
                        ;;
                    pesign)
                        if pesign \
                            --sign \
                            --force \
                            ${uefi_secureboot_cert_dir:+--certdir "$uefi_secureboot_cert_dir"} \
                            --certificate "${uefi_secureboot_cert_name}" \
                            --in "${uefi_outdir}/linux.efi" \
                            --out "$outfile" > /dev/null 2>&1 \
                            && [[ ! "$(pesign -S --in "${outfile}")" =~ 'No signatures found' ]]; then
                            _signed=true
                        fi
                        ;;
                esac
                if [[ -z $_signed ]]; then
                    rm -f -- "$outfile"
                    dfatal "*** Creating signed UEFI image file '$outfile' failed ***"
                    exit 1
                fi
            else
                if cp --reflink=auto "${uefi_outdir}/linux.efi" "$outfile"; then
                    dinfo "*** Creating UEFI image file '$outfile' done ***"
                else
                    rm -f -- "$outfile"
                    dfatal "Creation of $outfile failed"
                    exit 1
                fi
            fi
        else
            rm -f -- "$outfile"
            dfatal "*** Creating UEFI image file '$outfile' failed ***"
            exit 1
        fi
    fi
else
    if cp --reflink=auto "${DRACUT_TMPDIR}/initramfs.img" "$outfile"; then
        dinfo "*** Creating initramfs image file '$outfile' done ***"
    else
        rm -f -- "$outfile"
        dfatal "Creation of $outfile failed"
        exit 1
    fi
fi

if [[ $outfile_final ]]; then
    dinfo "*** Moving image file '$outfile' to '$outfile_final' ***"
    if mv -f "$outfile" "$outfile_final"; then
        dinfo "*** Moving image file '$outfile' to '$outfile_final' done ***"
        outfile="$outfile_final"
    else
        rm -f -- "$outfile_final"
        dfatal "Move of $outfile_final failed"
        exit 1
    fi
fi

freeze_ok_for_btrfs() {
    local dest_uuid root_uuid
    # If the output file is on btrfs, we need to make sure that it's
    # not on a subvolume of the same file system as the root FS.
    # Otherwise, fsfreeze() might freeze the entire system.
    # This is most conveniently checked by comparing the FS uuid.

    [[ "$(stat -f -c %T -- "/")" == "btrfs" ]] || return 0
    dest_uuid=$(findmnt -no uuid -T "$1")
    root_uuid=$(findmnt -no uuid -T "/")
    [[ $dest_uuid && $root_uuid && $dest_uuid != "$root_uuid" ]]
}

freeze_ok_for_fstype() {
    local outfile=$1
    local fstype

    [[ "$(stat -c %m -- "$outfile")" == "/" ]] && return 1
    fstype=$(stat -f -c %T -- "$outfile")
    case $fstype in
        msdos)
            return 1
            ;;
        zfs)
            return 1
            ;;
        tmpfs)
            return 1
            ;;
        btrfs)
            freeze_ok_for_btrfs "$outfile"
            ;;
        *)
            return 0
            ;;
    esac
}

# We sync/fsfreeze only if we're operating on a live booted system.
# It's possible for e.g. `kernel` to be installed as an RPM BuildRequires or equivalent,
# and there's no reason to sync, and *definitely* no reason to fsfreeze.
# Another case where this happens is rpm-ostree, which performs its own sync/fsfreeze
# globally.  See e.g. https://github.com/ostreedev/ostree/commit/8642ef5ab3fec3ac8eb8f193054852f83a8bc4d0
if [[ -d ${dracutsysrootdir-}/run/systemd/system ]]; then
    if ! sync "$outfile" 2> /dev/null; then
        dinfo "sync operation on newly created initramfs $outfile failed"
        exit 1
    fi

    # use fsfreeze only if we're not writing to /
    if [[ "$(stat -c %m -- "$outfile")" != "/" ]] && freeze_ok_for_fstype "$outfile"; then
        FSFROZEN="${outfile%/*}"
        if ! (fsfreeze -f "${FSFROZEN}" 2> /dev/null && fsfreeze -u "${FSFROZEN}" 2> /dev/null); then
            dwarn "Could not fsfreeze ${FSFROZEN}"
        fi
        unset FSFROZEN
    fi
fi

exit 0
