#
# parse the output of "dracut --profile" and produce profiling information
#
# Copyright 2011 Harald Hoyer <harald@redhat.com>
# Copyright 2011 Red Hat, Inc.  All rights reserved.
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
"""Sum up the time spent per source line in the output of "dracut --profile"."""

import operator
import re
import sys
from collections.abc import Iterable, Iterator

LOGPAT = re.compile(r"[+]+[ \t]+([^ \t]+)[ \t]+([^ \t:]+):[ ]+.*")


def parse(lines: Iterable[str]) -> Iterator[tuple[str, str]]:
    """Yield (timestamp, source line) for each trace line."""
    for line in lines:
        match = LOGPAT.match(line)
        if match:
            yield match.group(1), match.group(2)


def gen_times(entries: Iterable[tuple[str, str]]) -> Iterator[tuple[float, str]]:
    """Yield (time until the next trace line, source line)."""
    prev = None
    for entry in entries:
        if prev:
            delta = float(entry[0]) - float(prev[0])
            if delta > 0:
                yield delta, prev[1]
        prev = entry


def main() -> None:
    """Print the time spent per source line, sorted by time."""
    times: dict[str, float] = {}
    for delta, line in gen_times(parse(sys.stdin)):
        times[line] = times.get(line, 0) + delta

    for line, delta in sorted(times.items(), key=operator.itemgetter(1), reverse=True):
        print(line, delta)


if __name__ == "__main__":
    main()
