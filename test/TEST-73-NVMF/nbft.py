#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Generate an NBFT ACPI table.

Create an image of an NVMe Boot Firmware Table (NBFT), as defined by the
NVM Express Boot Specification, similar to what a pre-OS NVMe over TCP driver
would do. This is mainly useful for testing with QEMU's -acpitable.

Only the NVMe/TCP transport and only the descriptors used by the Linux tools
(control, host, HFI, subsystem namespace) are supported. The table is written
to standard output.

Examples:

  Create a table for booting from namespace 1 of subsystem
  nqn.2009-06.dracut:root at 192.168.50.1:4420 through a statically
  configured interface:

    HOSTID=3f1d5c2e-8a4b-4e6f-9c1d-2b7a0e5f4d31
    nbft.py --host nqn=nqn.2014-08.org.nvmexpress:uuid:$HOSTID,id=$HOSTID \\
        --hfi ip=192.168.50.101,prefix=24,mac=52:54:00:12:34:00 \\
        --subsystem ip=192.168.50.1,nqn=nqn.2009-06.dracut:root >nbft.table

  Start a QEMU virtual machine with the table:

    qemu-kvm -acpitable file=nbft.table

See also: the NVM Express Boot Specification
(https://nvmexpress.org/specifications/) and libnvme's nbft.h
(https://github.com/linux-nvme/libnvme/blob/master/src/nvme/nbft.h).
"""

# Like TEST-70-ISCSI/ibft.py, this is a standalone script and does not share
# code with it, so similar helpers and options are expected.
# pylint: disable=duplicate-code

import argparse
import ipaddress
import struct
import sys
import uuid
from enum import IntEnum


class StructureId(IntEnum):
    """Descriptor structure IDs."""

    CONTROL = 1
    HOST = 2
    HFI = 3
    SSNS = 4
    HFI_TRINFO = 7


class TransportType(IntEnum):
    """NVMe transport types."""

    TCP = 3


class Origin(IntEnum):
    """NL_PREFIX_ORIGIN values for the HFI IP address origin."""

    MANUAL = 1
    DHCP = 3


# Structure formats (little-endian). A heap object descriptor is
# (offset, length), the offset is relative to the start of the table.

# signature, length, major_revision, checksum, oem_id, oem_table_id,
# oem_revision, creator_id, creator_revision, heap_offset, heap_length,
# driver_dev_path_sig (offset, length), minor_revision
HEADER_FMT = "<4sIBB6s8sI4sIIIIHB13x"
# structure_id, major_revision, minor_revision, csl, flags,
# hdesc (offset, length), hsv,
# hfio, hfil, hfiv, num_hfi, ssnso, ssnsl, ssnsv, num_ssns,
# seco, secl, secv, num_sec, disco, discl, discv, num_disc
CONTROL_FMT = "<BBBxHBxIHBxIHBBIHBBIHBBIHBB16x"
# structure_id, flags, host_id, host_nqn (offset, length)
HOST_FMT = "<BB16sIH8x"
# structure_id, index, flags, trtype, trinfo (offset, length)
HFI_FMT = "<BBBB12xIH10x"
# structure_id, version, trtype, trinfo_version, hfi_index, flags,
# pci_sbdf, mac_addr, vlan, ip_origin, ip_address, subnet_mask_prefix,
# ip_gateway, route_metric, primary_dns, secondary_dns, dhcp_server,
# host_name (offset, length)
HFI_TRINFO_FMT = "<BBBBHBI6sHB16sB16sxH16s16s16sIH18x"
# structure_id, index, flags, trtype, trflags,
# primary_discovery_ctrl_index, subsys_traddr (offset, length),
# subsys_trsvcid (offset, length), subsys_port_id, nsid, nidt, nid,
# security_desc_index, primary_hfi_desc_index,
# secondary_hfi_assoc (offset, length), subsys_ns_nqn (offset, length),
# ssns_extended_info_desc (offset, length)
SSNS_FMT = "<BHHBHBxIHIHHIB16sBBxIHIHIH62x"

HEADER_LEN = struct.calcsize(HEADER_FMT)
CONTROL_LEN = struct.calcsize(CONTROL_FMT)
HOST_LEN = struct.calcsize(HOST_FMT)
HFI_LEN = struct.calcsize(HFI_FMT)
HFI_TRINFO_LEN = struct.calcsize(HFI_TRINFO_FMT)
SSNS_LEN = struct.calcsize(SSNS_FMT)

DEFAULT_HOST_NQN = (
    "nqn.2014-08.org.nvmexpress:uuid:00000000-0000-0000-0000-000000000000"
)


def ip(value: str) -> bytes:
    """Encode an IPv4 (as IPv4-mapped IPv6) or IPv6 address in 16 bytes."""
    try:
        addr = ipaddress.ip_address(value)
    except ValueError:
        sys.exit(f"{value} is not an INET or INET6 address")
    if addr.version == 4:
        addr = ipaddress.IPv6Address(f"::ffff:{addr}")
    return addr.packed


def optional_ip(val: dict[str, str], key: str) -> bytes:
    """Encode the address val[key], or return 16 zero bytes if it is unset."""
    return ip(val[key]) if key in val else bytes(16)


def mac(value: str) -> bytes:
    """Encode a MAC address aa:bb:cc:dd:ee:ff in 6 bytes."""
    try:
        data = bytes(int(octet, 16) for octet in value.split(":"))
    except ValueError:
        sys.exit(f"{value} is not a MAC address")
    if len(data) != 6:
        sys.exit(f"{value} is not a MAC address")
    return data


def pci(value: str) -> int:
    """Encode a PCI address bus:device.function as PCI Express Routing ID."""
    try:
        bus, devfn = value.split(":")
        dev, fn = devfn.split(".")
        return int(bus, 16) << 8 | int(dev, 16) << 3 | int(fn, 16)
    except ValueError:
        sys.exit(f"{value} is not a PCI address")


def host_id(value: str) -> bytes:
    """Encode a UUID in 16 bytes."""
    try:
        return uuid.UUID(value).bytes
    except ValueError:
        sys.exit(f"{value} is not a UUID")


def number(option: str, key: str, value: str) -> int:
    """Convert the value of key in the given option to an integer."""
    try:
        return int(value)
    except ValueError:
        sys.exit(f"--{option}: {key}={value} is not a number")


def parse_kv(
    option: str, value: str, allowed: list[str], required: list[str] | None = None
) -> dict[str, str]:
    """Parse key=value,... into a dict, rejecting unknown keys."""
    result = {}
    for item in value.split(","):
        key, sep, val = item.partition("=")
        if not sep:
            sys.exit(f"--{option}: {item} is missing a value")
        result[key] = val
    extra = set(result) - set(allowed)
    if extra:
        sys.exit(f"Extra arguments to --{option}: {', '.join(sorted(extra))}")
    for key in required or []:
        if key not in result:
            sys.exit(f"--{option} needs an {key}")
    return result


def parse_args() -> argparse.Namespace:
    """Parse the command line arguments."""
    assert __doc__ is not None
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
        "--host",
        metavar="nqn=<nqn>,id=<uuid>",
        help="configure the host descriptor; nqn defaults to "
        f"{DEFAULT_HOST_NQN}, id to all zeroes",
    )
    parser.add_argument(
        "--hfi",
        action="append",
        default=[],
        metavar="ip=<ip>[,prefix=<prefix>][,gw=<ip>][,dns1=<ip>][,dns2=<ip>]"
        "[,dhcp=<ip>][,vlan=<id>][,mac=<mac>][,pci=<pci>][,hostname=<hostname>]",
        help="add a Host Fabric Interface (HFI) descriptor with its NVMe/TCP "
        "transport info (can be repeated, the HFIs are numbered from 1 in the "
        "order given); ip is mandatory (IPv4 or IPv6); with gw the HFI is "
        "marked as the default route; with dhcp the address was obtained by "
        "DHCP and the OS is expected to use DHCP on this interface, too; "
        "vlan 0 means none; pci is e.g. 00:03.0",
    )
    parser.add_argument(
        "--subsystem",
        action="append",
        default=[],
        metavar="ip=<ip>,nqn=<nqn>[,port=<port>][,nsid=<nsid>][,hfi=<index>]",
        help="add a Subsystem Namespace (SSNS) descriptor (can be repeated); "
        "ip (transport address) and nqn (subsystem NQN) are mandatory; "
        "port defaults to 4420, nsid to 1 and hfi (index of the HFI used to "
        "connect to the subsystem) to 1",
    )
    return parser.parse_args()


class Heap:
    """The heap of the table, which holds the variable-length objects."""

    def __init__(self, offset: int) -> None:
        self.offset = offset
        self.data = bytearray()

    def add(self, data: bytes, length: int | None = None) -> tuple[int, int]:
        """Append an object to the heap, return its (offset, length)."""
        off = self.offset + len(self.data)
        self.data.extend(data)
        return off, len(data) if length is None else length

    def add_str(self, value: str) -> tuple[int, int]:
        """Append a string to the heap. Its length excludes the NUL."""
        if not value:
            return 0, 0
        data = value.encode()
        return self.add(data + b"\0", len(data))


def layout(num_hfis: int, num_ssnss: int) -> tuple[int, int, int, int]:
    """Return the offsets of the host, HFI and SSNS descriptors and the heap.

    The descriptors follow the header and the control descriptor, the heap
    follows the descriptors.
    """
    host_off = HEADER_LEN + CONTROL_LEN
    hfi_off = host_off + HOST_LEN
    ssns_off = hfi_off + HFI_LEN * num_hfis
    heap_off = ssns_off + SSNS_LEN * num_ssnss
    return host_off, hfi_off, ssns_off, heap_off


def pack_control(num_hfis: int, num_ssnss: int) -> bytes:
    """Pack the control descriptor."""
    host_off, hfi_off, ssns_off, _ = layout(num_hfis, num_ssnss)
    return struct.pack(
        CONTROL_FMT,
        StructureId.CONTROL,
        1,
        0,
        CONTROL_LEN,
        0x01,  # valid
        host_off,
        HOST_LEN,
        1,
        hfi_off if num_hfis else 0,
        HFI_LEN,
        1,
        num_hfis,
        ssns_off if num_ssnss else 0,
        SSNS_LEN,
        1,
        num_ssnss,
        *(0, 0, 0, 0),  # no security profiles
        *(0, 0, 0, 0),  # no discovery controllers
    )


def pack_host(arg: str | None, heap: Heap) -> bytes:
    """Pack the host descriptor configured by the --host argument."""
    host_nqn = DEFAULT_HOST_NQN
    hostid = bytes(16)
    if arg:
        val = parse_kv("host", arg, ["nqn", "id"])
        host_nqn = val.get("nqn", host_nqn)
        if "id" in val:
            hostid = host_id(val["id"])
    return struct.pack(
        HOST_FMT,
        StructureId.HOST,
        0x07,  # valid, host ID and host NQN configured
        hostid,
        *heap.add_str(host_nqn),
    )


def pack_hfi(index: int, arg: str, heap: Heap) -> bytes:
    """Pack the HFI descriptor configured by a --hfi argument.

    Its transport info descriptor is added to the heap.
    """
    val = parse_kv(
        "hfi",
        arg,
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
        required=["ip"],
    )
    flags = 0x01  # valid
    if "gw" in val:
        flags |= 0x02  # global route
    if "dhcp" in val:
        flags |= 0x04  # DHCP override
    trinfo = struct.pack(
        HFI_TRINFO_FMT,
        StructureId.HFI_TRINFO,
        1,
        TransportType.TCP,
        1,
        index,
        flags,
        pci(val["pci"]) if "pci" in val else 0,
        mac(val["mac"]) if "mac" in val else bytes(6),
        number("hfi", "vlan", val.get("vlan", "0")),
        Origin.DHCP if "dhcp" in val else Origin.MANUAL,
        ip(val["ip"]),
        number("hfi", "prefix", val.get("prefix", "0")),
        optional_ip(val, "gw"),
        0,  # route metric
        optional_ip(val, "dns1"),
        optional_ip(val, "dns2"),
        optional_ip(val, "dhcp"),
        *heap.add_str(val.get("hostname", "")),
    )
    return struct.pack(
        HFI_FMT,
        StructureId.HFI,
        index,
        0x01,  # valid
        TransportType.TCP,
        *heap.add(trinfo),
    )


def pack_ssns(index: int, arg: str, num_hfis: int, heap: Heap) -> bytes:
    """Pack the SSNS descriptor configured by a --subsystem argument."""
    val = parse_kv(
        "subsystem", arg, ["ip", "nqn", "port", "nsid", "hfi"], required=["ip", "nqn"]
    )
    # The transport service ID is stored as a string
    port = val.get("port", "4420")
    number("subsystem", "port", port)
    nsid = number("subsystem", "nsid", val.get("nsid", "1"))
    hfi = number("subsystem", "hfi", val.get("hfi", "1"))
    if not 1 <= hfi <= num_hfis:
        sys.exit(f"Subsystem {index} refers to a missing HFI {hfi}")
    traddr = heap.add(ip(val["ip"]))
    trsvcid = heap.add_str(port)
    # libnvme requires a non-empty secondary HFI association list.
    # Repeat the primary HFI, which libnvme skips as a duplicate.
    # An unused (0) entry crashes libnvme <= 1.16.2.
    secondary_hfi_assoc = heap.add(bytes([hfi]))
    nqn = heap.add_str(val["nqn"])
    return struct.pack(
        SSNS_FMT,
        StructureId.SSNS,
        index,
        0x01,  # valid
        TransportType.TCP,
        0x01,  # transport flags valid, no digests
        0,  # no discovery controller
        *traddr,
        *trsvcid,
        0,  # subsystem port ID
        nsid,
        0,  # no namespace ID
        bytes(16),
        0,  # no security profile
        hfi,
        *secondary_hfi_assoc,
        *nqn,
        0,  # no extended info
        0,
    )


def pack_header(
    args: argparse.Namespace, length: int, heap: Heap, checksum: int
) -> bytes:
    """Pack the table header."""
    return struct.pack(
        HEADER_FMT,
        b"NBFT",
        length,
        1,  # major revision
        checksum,
        args.oemid.encode(),
        args.tableid.encode(),
        1,  # OEM revision
        b"DRCT",
        1,  # creator revision
        heap.offset,
        len(heap.data),
        0,  # no driver device path signature
        0,
        0,  # minor revision
    )


def build_table(args: argparse.Namespace) -> bytes:
    """Build the NBFT configured by the command line arguments."""
    num_hfis = len(args.hfi)
    num_ssnss = len(args.subsystem)
    if num_hfis > 255:
        sys.exit("NBFT supports at most 255 HFIs")
    if num_ssnss > 255:
        sys.exit("NBFT supports at most 255 subsystem namespaces")

    heap = Heap(layout(num_hfis, num_ssnss)[3])
    host = pack_host(args.host, heap)
    hfis = b"".join(pack_hfi(i, arg, heap) for i, arg in enumerate(args.hfi, 1))
    ssnss = b"".join(
        pack_ssns(i, arg, num_hfis, heap) for i, arg in enumerate(args.subsystem, 1)
    )
    body = pack_control(num_hfis, num_ssnss) + host + hfis + ssnss + heap.data
    length = HEADER_LEN + len(body)

    # The bytes of the whole table must sum up to zero
    checksum = -sum(pack_header(args, length, heap, 0) + body) & 0xFF
    return pack_header(args, length, heap, checksum) + body


def main() -> None:
    """Write the NBFT configured by the command line arguments to stdout."""
    sys.stdout.buffer.write(build_table(parse_args()))


if __name__ == "__main__":
    main()
