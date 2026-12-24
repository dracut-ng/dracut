#!/bin/sh

command -v getargs > /dev/null || . /lib/dracut-lib.sh

cmd_dns=$(getargs nameserver)
if ! status=$(networkctl --json=short status 2> /dev/null) \
    || ! net_dns=$(printf '%s\n' "$status" | jq -r '
        # Format 16-byte IPv6 Address array as hex (needed for systemd < 260)
        def hex: "0123456789abcdef"[.:.+1];
        def byte_to_hex: (. / 16 | floor | hex) + (. % 16 | hex);
        def ipv6:
            [range(0; 16; 2) as $i | (.[$i] | byte_to_hex) + (.[$i + 1] | byte_to_hex)]
            | join(":");
        def dns_address:
            .AddressString // (
                if .Family == 2 then
                    .Address | join(".")
                elif .Family == 10 then
                    .Address | ipv6
                else
                    empty
                end
            );

        .Interfaces[]? as $link
        | $link.DNS[]?
        # resolv.conf only supports default port 53
        | select((.Port // 0) == 0 or .Port == 53)
        | dns_address
        # Link-local IPv6 DNS servers need the interface zone suffix
        | if startswith("fe80:") then "\(.)%\($link.Name)" else . end
    ' 2> /dev/null); then
    [ -n "$cmd_dns" ] || exit 0
    net_dns=""
fi

mkdir -p /run/initramfs
for s in $cmd_dns $net_dns; do
    echo "nameserver $s"
done > /run/initramfs/resolv.conf.tmp
mv /run/initramfs/resolv.conf.tmp /run/initramfs/resolv.conf
