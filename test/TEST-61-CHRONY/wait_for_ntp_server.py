#!/usr/bin/python3
"Wait for a local NTP server to respond to NTP probes."

import argparse
import logging
import os
import socket
import struct
import sys
import time


def parse_args() -> argparse.Namespace:
    """Parse the command line arguments."""
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("pid", type=int, help="PID of the NTP server process")
    parser.add_argument("port", type=int, help="UDP port NTP server is listening on")
    parser.add_argument(
        "-t",
        "--timeout",
        type=float,
        default=60.0,
        help="Maximum time in seconds to wait (default: %(default)s)",
    )
    parser.add_argument(
        "-v",
        "--verbose",
        action="store_true",
        help="Enable verbose logging for each probe attempt",
    )
    return parser.parse_args()


def wait_for_ntp(pid: int, port: int, timeout: float) -> bool:
    """Wait until the NTP server responds; return False on timeout or exit."""
    logger = logging.getLogger(__name__)
    deadline = time.monotonic() + timeout
    # Minimal 48-byte NTPv4 client request packet (LI=0, VN=4, Mode=3 -> 0x23)
    pkt = b"\x23" + b"\x00" * 47
    last_error = ""

    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as sock:
        sock.settimeout(0.1)
        while time.monotonic() < deadline:
            try:
                os.kill(pid, 0)
            except ProcessLookupError:
                logger.error("NTP server (pid %d) exited before becoming ready.", pid)
                return False
            except PermissionError:
                pass  # Process exists, owned by another user

            try:
                sock.sendto(pkt, ("127.0.0.1", port))
                data, peer = sock.recvfrom(48)
                if len(data) >= 48:
                    li_vn_mode, stratum = struct.unpack("!BB", data[:2])
                    mode = li_vn_mode & 0x07
                    if peer == ("127.0.0.1", port) and mode == 4 and 0 < stratum < 16:
                        logger.info(
                            "NTP server ready on 127.0.0.1:%d (mode=%d, stratum=%d).",
                            port,
                            mode,
                            stratum,
                        )
                        return True
                    last_error = (
                        f"unexpected NTP response (mode={mode}, stratum={stratum})"
                    )
                else:
                    last_error = f"short NTP response ({len(data)} bytes)"
            except OSError as error:
                last_error = str(error)

            logger.info("Probe to 127.0.0.1:%d not ready yet: %s", port, last_error)
            time.sleep(0.05)

    logger.error(
        "Timed out after %ss waiting for NTP server (pid %d) on 127.0.0.1:%d%s.",
        timeout,
        pid,
        port,
        f" (last error: {last_error})" if last_error else "",
    )
    return False


def main() -> int:
    """Wait for the NTP server and return the exit code."""
    args = parse_args()
    logging.basicConfig(
        level=logging.INFO if args.verbose else logging.WARNING,
        format="%(asctime)s %(filename)s %(levelname)s: %(message)s",
        stream=sys.stderr,
    )
    return 0 if wait_for_ntp(args.pid, args.port, args.timeout) else 1


if __name__ == "__main__":
    sys.exit(main())
