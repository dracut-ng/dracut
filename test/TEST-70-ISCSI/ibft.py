#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
#
# Copyright (C) 2019 Lubomir Rintel
"""Generate an iBFT ACPI table.

Create an image of an iBFT (iSCSI Boot Firmware Table) ACPI table similar to
what a real network boot firmware would do. This is mainly useful for testing.

Examples:

  Generate an iBFT image with a single NIC while pretending to be iPXE:

    nic=ip=192.168.50.101,prefix=24,gw=192.168.50.1,dns1=192.168.50.1
    nic=$nic,dhcp=192.168.50.1,vlan=0,mac=52:54:00:12:34:56,pci=00:02.0
    ibft.py --oemid FENSYS --tableid iPXE \\
        --nic "$nic,hostname=iscsi-1" --target ip=192.168.50.1 >ibft.img

  Generate an iBFT image for two NICs:

    nic0=ip=192.168.50.101,prefix=24,gw=192.168.50.1,dns1=192.168.50.1
    nic0=$nic0,dhcp=192.168.50.1,mac=52:54:00:12:34:00,pci=00:03.0
    nic1=ip=192.168.51.101,prefix=24,gw=192.168.51.1,dns1=192.168.51.1
    nic1=$nic1,dhcp=192.168.51.1,mac=52:54:00:12:34:01,pci=00:04.0
    ibft.py --initiator iqn=iqn.1994-05.com.redhat:633114aacf2 \\
        --nic "$nic0" --nic "$nic1" \\
        --target ip=192.168.50.1,port=3260,lun=1,name=iqn.2009-06.dracut:target0 \\
        --target ip=192.168.51.1,port=3260,lun=2,name=iqn.2009-06.dracut:target1 \\
        >ibft.img

  Use the image with QEMU:

    qemu-system-x86_64 -acpitable file=ibft.img

Limitations: no support for CHAP secrets.

See also: qemu(1), the iSCSI Boot Firmware Table (iBFT) specification and the
NL_PREFIX_ORIGIN enumeration (for the NIC prefix origin values).
"""

import argparse
import ipaddress
import struct
import sys
from dataclasses import dataclass
from enum import IntEnum


class StructureId(IntEnum):
    """Structure IDs."""

    CONTROL = 1
    INITIATOR = 2
    NIC = 3
    TARGET = 4


class Origin(IntEnum):
    """NIC prefix origin (NL_PREFIX_ORIGIN)."""

    MANUAL = 1
    DHCP = 3


# Structure flags: block valid, firmware boot selected
FLAGS = 0x03

DEFAULT_IQN = "iqn.2009-06.dracut:initiator0"

# Structure formats (little-endian), without trailing alignment padding.
# signature, length, revision, checksum, oem_id, oem_table_id, reserved
TABLE_HDR_FMT = "<4sIBB6s8s24s"
# id, version, length, index, flags,
# extensions, initiator_off, nic0_off, tgt0_off, nic1_off, tgt1_off, ext*
CONTROL_FMT = "<BBHBBHHHHHH"
# id, version, length, index, flags,
# isns_adr, slp_adr, radius1_adr, radius2_adr, iqn_len, iqn_off
INITIATOR_FMT = "<BBHBB16s16s16s16sHH"
# id, version, length, index, flags,
# adr, prefix, origin, gw, dns1, dns2, dhcp, vlan_id, mac, pci_bdf,
# hostname_len, hostname_off
NIC_FMT = "<BBHBB16sBB16s16s16s16sH6sHHH"
# id, version, length, index, flags,
# tgt_adr, tgt_port, tgt_lun, chap_type, nic_id, tgt_len, tgt_off,
# chap_name_len, chap_name_off, chap_secret_len, chap_secret_off,
# rchap_name_len, rchap_name_off, rchap_secret_len, rchap_secret_off
TARGET_FMT = "<BBHBB16sH8sBBHHHHHHHHHH"


def align8(data: bytes) -> bytes:
    """Pad data with NUL bytes to a multiple of 8 bytes."""
    return data + b"\0" * (-len(data) % 8)


def aligned_size(fmt: str, extra: int = 0) -> int:
    """Size of a structure plus extra bytes, padded to a multiple of 8 bytes."""
    size = struct.calcsize(fmt) + extra
    return size + (-size % 8)


def cstr(value: str) -> bytes:
    """Encode a NUL terminated string."""
    return value.encode() + b"\0"


def ip(value: str) -> bytes:
    """Encode an IPv4 (as IPv4-mapped IPv6) or IPv6 address in 16 bytes."""
    try:
        addr = ipaddress.ip_address(value)
    except ValueError:
        sys.exit(f"{value} is not an INET or INET6 address")
    if addr.version == 4:
        return ipaddress.IPv6Address(f"::ffff:{addr}").packed
    return addr.packed


def mac(value: str) -> bytes:
    """Encode a MAC address in 6 bytes."""
    try:
        data = bytes(int(octet, 16) for octet in value.split(":"))
    except ValueError:
        sys.exit(f"{value} is not a MAC address")
    if len(data) != 6:
        sys.exit(f"{value} is not a MAC address")
    return data


def pci(value: str) -> int:
    """Encode a PCI address bus:device.function as bus/device/function."""
    try:
        bus, devfn = value.split(":")
        dev, fn = devfn.split(".")
        return int(bus, 16) << 8 | int(dev, 16) << 3 | int(fn, 16)
    except ValueError:
        sys.exit(f"{value} is not a PCI address")


def number(option: str, key: str, value: str, maximum: int) -> int:
    """Parse the decimal number of a key of an option (0 to maximum)."""
    try:
        result = int(value)
    except ValueError:
        result = -1
    if not 0 <= result <= maximum:
        sys.exit(f"--{option}: {key}={value} is not a number from 0 to {maximum}")
    return result


def lun(value: int) -> bytes:
    """Encode a single level LUN in 8 bytes."""
    return bytes([0, value, 0, 0, 0, 0, 0, 0])


@dataclass
class Initiator:
    """iBFT initiator structure."""

    isns: bytes = b""
    slp: bytes = b""
    radius1: bytes = b""
    radius2: bytes = b""
    iqn: bytes = cstr(DEFAULT_IQN)
    iqn_off: int = 0

    def pack(self) -> bytes:
        """Pack the initiator structure."""
        return align8(
            struct.pack(
                INITIATOR_FMT,
                StructureId.INITIATOR,
                1,
                struct.calcsize(INITIATOR_FMT),
                0,
                FLAGS,
                self.isns,
                self.slp,
                self.radius1,
                self.radius2,
                len(self.iqn) - 1,
                self.iqn_off,
            )
        )


@dataclass
class Nic:  # pylint: disable=too-many-instance-attributes
    """iBFT NIC structure (the attributes mirror the structure fields)."""

    index: int
    ip: bytes
    prefix: int
    origin: Origin
    gw: bytes
    dns1: bytes
    dns2: bytes
    dhcp: bytes
    vlan: int
    mac: bytes
    pci: int
    hostname: bytes
    hostname_off: int = 0

    def pack(self) -> bytes:
        """Pack the NIC structure."""
        return align8(
            struct.pack(
                NIC_FMT,
                StructureId.NIC,
                1,
                struct.calcsize(NIC_FMT),
                self.index,
                FLAGS,
                self.ip,
                self.prefix,
                self.origin,
                self.gw,
                self.dns1,
                self.dns2,
                self.dhcp,
                self.vlan,
                self.mac,
                self.pci,
                len(self.hostname) - 1,
                self.hostname_off,
            )
        )


@dataclass
class Target:
    """iBFT target structure."""

    index: int
    ip: bytes
    port: int
    lun: bytes
    nic: int
    name: bytes
    name_off: int = 0

    def pack(self) -> bytes:
        """Pack the target structure (without CHAP)."""
        return align8(
            struct.pack(
                TARGET_FMT,
                StructureId.TARGET,
                1,
                struct.calcsize(TARGET_FMT),
                self.index,
                FLAGS,
                self.ip,
                self.port,
                self.lun,
                0,
                self.nic,
                len(self.name) - 1,
                self.name_off,
                *([0] * 8),
            )
        )


def opt_ip(val: dict[str, str], key: str) -> bytes:
    """Encode the optional address val[key], or return empty bytes."""
    return ip(val[key]) if key in val else b""


def parse_kv(option: str, value: str, allowed: list[str]) -> dict[str, str]:
    """Parse key=value,... into a dict, rejecting unknown keys."""
    result: dict[str, str] = {}
    for item in value.split(","):
        key, sep, val = item.partition("=")
        if not sep:
            sys.exit(f"--{option}: {item} is missing a value")
        result[key] = val
    extra = set(result) - set(allowed)
    if extra:
        sys.exit(f"Extra arguments to --{option}: {', '.join(sorted(extra))}")
    return result


def parse_initiator(values: list[str]) -> Initiator:
    """Parse the --initiator options. Later options override earlier ones."""
    val: dict[str, str] = {}
    for value in values:
        val.update(
            parse_kv("initiator", value, ["isns", "slp", "radius1", "radius2", "iqn"])
        )
    return Initiator(
        isns=opt_ip(val, "isns"),
        slp=opt_ip(val, "slp"),
        radius1=opt_ip(val, "radius1"),
        radius2=opt_ip(val, "radius2"),
        iqn=cstr(val.get("iqn", DEFAULT_IQN)),
    )


def parse_nic(index: int, value: str) -> Nic:
    """Parse a --nic option."""
    val = parse_kv(
        "nic",
        value,
        [
            "ip",
            "prefix",
            "gw",
            "dns1",
            "dns2",
            "dhcp",
            "vlan",
            "mac",
            "pci",
            "hostname",
        ],
    )
    if "ip" not in val:
        sys.exit("--nic needs an ip")
    return Nic(
        index=index,
        ip=ip(val["ip"]),
        prefix=number("nic", "prefix", val.get("prefix", "0"), 128),
        origin=Origin.DHCP if "dhcp" in val else Origin.MANUAL,
        gw=opt_ip(val, "gw"),
        dns1=opt_ip(val, "dns1"),
        dns2=opt_ip(val, "dns2"),
        dhcp=opt_ip(val, "dhcp"),
        vlan=number("nic", "vlan", val.get("vlan", "0"), 4095),
        mac=mac(val["mac"]) if "mac" in val else b"",
        pci=pci(val["pci"]) if "pci" in val else 0,
        hostname=cstr(val.get("hostname", "client")),
    )


def parse_target(index: int, value: str) -> Target:
    """Parse a --target option."""
    val = parse_kv("target", value, ["ip", "port", "lun", "nic", "name"])
    if "ip" not in val:
        sys.exit("--target needs an ip")
    return Target(
        index=index,
        ip=ip(val["ip"]),
        port=number("target", "port", val.get("port", "3260"), 0xFFFF),
        lun=lun(number("target", "lun", val.get("lun", "1"), 0xFF)),
        nic=number("target", "nic", val.get("nic", "0"), 0xFF),
        name=cstr(val.get("name", f"iqn.2009-06.dracut:target{index}")),
    )


def pack_control(initiator_off: int, nic_offs: list[int], tgt_offs: list[int]) -> bytes:
    """Pack the control structure.

    The first two NICs and targets have fixed slots in the control structure,
    any further ones are stored in its expansion slots.
    """

    def slot(offs: list[int], i: int) -> int:
        return offs[i] if i < len(offs) else 0

    expansions = nic_offs[2:] + tgt_offs[2:]
    control = struct.pack(
        CONTROL_FMT,
        StructureId.CONTROL,
        1,
        struct.calcsize(CONTROL_FMT) + 2 * len(expansions),
        0,
        0,
        0,
        initiator_off,
        slot(nic_offs, 0),
        slot(tgt_offs, 0),
        slot(nic_offs, 1),
        slot(tgt_offs, 1),
    )
    return align8(control + struct.pack(f"<{len(expansions)}H", *expansions))


def pack_table_header(oemid: str, tableid: str, length: int, checksum: int) -> bytes:
    """Pack the ACPI table header."""
    return align8(
        struct.pack(
            TABLE_HDR_FMT,
            b"iBFT",
            length,
            1,
            checksum,
            oemid.encode(),
            tableid.encode(),
            b"",
        )
    )


def build_table(
    oemid: str,
    tableid: str,
    initiator: Initiator,
    nics: list[Nic],
    targets: list[Target],
) -> bytes:
    """Lay out and pack the complete iBFT table."""
    # Every structure size is fixed, so all offsets can be computed upfront:
    # the header, the control structure, the initiator, the NICs, the targets
    # and finally the strings.
    expansions = max(0, len(nics) - 2) + max(0, len(targets) - 2)
    initiator_off = aligned_size(TABLE_HDR_FMT) + aligned_size(
        CONTROL_FMT, 2 * expansions
    )
    offset = initiator_off + aligned_size(INITIATOR_FMT)
    nic_offs = [offset + i * aligned_size(NIC_FMT) for i in range(len(nics))]
    offset += len(nics) * aligned_size(NIC_FMT)
    tgt_offs = [offset + i * aligned_size(TARGET_FMT) for i in range(len(targets))]
    offset += len(targets) * aligned_size(TARGET_FMT)

    initiator.iqn_off = offset
    offset += len(initiator.iqn)
    for nic in nics:
        nic.hostname_off = offset
        offset += len(nic.hostname)
    for target in targets:
        target.name_off = offset
        offset += len(target.name)

    body = b"".join(
        [
            pack_control(initiator_off, nic_offs, tgt_offs),
            initiator.pack(),
            *(nic.pack() for nic in nics),
            *(target.pack() for target in targets),
            initiator.iqn,
            *(nic.hostname for nic in nics),
            *(target.name for target in targets),
        ]
    )

    # The checksum makes all bytes of the table sum up to zero.
    checksum = -sum(pack_table_header(oemid, tableid, offset, 0) + body) & 0xFF
    return pack_table_header(oemid, tableid, offset, checksum) + body


def parse_args() -> argparse.Namespace:
    """Parse the command line arguments."""
    parser = argparse.ArgumentParser(
        description=__doc__.split("\n\n", 1)[0],
        epilog=__doc__.split("\n\n", 1)[1],
        formatter_class=argparse.RawDescriptionHelpFormatter,
    )
    parser.add_argument(
        "--oemid",
        default="DRACUT",
        help="OEM ID, limited to 6 characters (default: %(default)s)",
    )
    parser.add_argument(
        "--tableid",
        default="TEST",
        help="OEM table ID, limited to 8 characters (default: %(default)s)",
    )
    parser.add_argument(
        "--initiator",
        action="append",
        default=[],
        metavar="isns=<ip>,slp=<ip>,radius1=<ip>,radius2=<ip>,iqn=<iqn>",
        help="configure the initiator structure (can be repeated); "
        f"iqn defaults to {DEFAULT_IQN}",
    )
    parser.add_argument(
        "--nic",
        action="append",
        default=[],
        metavar="ip=<ip>[,prefix=<prefix>][,gw=<ip>][,dns1=<ip>][,dns2=<ip>]"
        "[,dhcp=<ip>][,vlan=<id>][,mac=<mac>][,pci=<pci>][,hostname=<hostname>]",
        help="add a NIC structure (can be repeated); "
        "the prefix origin is DHCP if dhcp is set, manual otherwise; "
        "hostname defaults to client",
    )
    parser.add_argument(
        "--target",
        action="append",
        default=[],
        metavar="ip=<ip>[,port=<port>][,lun=<lun>][,nic=<index>][,name=<iqn>]",
        help="add a target structure (can be repeated); "
        "port defaults to 3260, lun to 1, nic to 0 and "
        "name to iqn.2009-06.dracut:target<index>",
    )
    return parser.parse_args()


def main() -> None:
    """Generate the iBFT table and write it to stdout."""
    args = parse_args()
    initiator = parse_initiator(args.initiator)
    nics = [parse_nic(index, value) for index, value in enumerate(args.nic)]
    targets = [parse_target(index, value) for index, value in enumerate(args.target)]
    table = build_table(args.oemid, args.tableid, initiator, nics, targets)
    sys.stdout.buffer.write(table)


if __name__ == "__main__":
    main()
