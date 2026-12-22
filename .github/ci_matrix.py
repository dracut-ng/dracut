#!/usr/bin/python3
"""Compute the job matrix of the daily tests of a container.

Every daily test workflow .github/workflows/daily-<container>.yml calls the
reusable workflow .github/workflows/daily.yml for one container, with these
inputs:

    container      the container image, e.g. fedora:latest
    variants       the variants to run, e.g. "hostonlystrict omitsystemd"
    skip           the tests not to run, e.g. "70 71  # reason" per line
    architectures  the architectures to run on, "amd arm" by default

daily.yml runs this script to compute the job matrix from these inputs and
the test/TEST-*/test.sh files, so the lists of tests are not written down in
any workflow. A container runs every test on every architecture, minus the
skipped ones. A new test runs everywhere without changing a workflow.

A test can declare the variants it is run again with, and a timeout that is
longer than the default one of the architecture, in comment lines of its
test.sh:

    # CI variants: hostonlystrict omitsystemd
    # CI timeout: amd=20 arm=60

A test runs again with each variant that both the test and the container
declare.

A skip line names one or more tests, optionally followed by architectures
and variants to skip them only there, and a comment with the reason:

    60  # https://github.com/dracut-ng/dracut/issues/2522
    70 71  # the container has no tgtd
    12 arm  # no UEFI firmware for arm in the container

Run with --check to check the tests and all daily workflows, with --workflow
to print the job matrix of one daily workflow.
"""

import argparse
import dataclasses
import json
import os
import pathlib
import re
import sys

TESTS_DIR = pathlib.Path("test")
WORKFLOWS_DIR = pathlib.Path(".github/workflows")
DAILY_WORKFLOW = "./.github/workflows/daily.yml"

# GitHub allows at most 256 jobs per matrix
MAX_JOBS = 256


@dataclasses.dataclass(frozen=True)
class Architecture:
    """A GitHub runner architecture."""

    runner: str
    # Default timeout of a job in minutes
    timeout: int


ARCHITECTURES = {
    "amd": Architecture("ubuntu-24.04", 10),
    "arm": Architecture("ubuntu-24.04-arm", 40),
}


@dataclasses.dataclass(frozen=True)
class Variant:
    """Run a test again with a different configuration."""

    # Used in the job name after "with"
    description: str
    # Environment of test-container.sh
    env: dict[str, str]
    # Timeouts in minutes that are longer than the default ones
    timeouts: dict[str, int] = dataclasses.field(default_factory=dict)


SLOW = {"amd": 20, "arm": 60}

VARIANTS = {
    "systemd-networkd": Variant(
        "systemd-networkd", {"USE_NETWORK": "systemd-networkd"}
    ),
    "network-legacy": Variant(
        "network-legacy",
        {"USE_NETWORK": "network-legacy", "CONFIGURE_ARG": "--enable-network-legacy"},
        SLOW,
    ),
    "hostonlystrict": Variant(
        "hostonly-mode strict", {"TEST_DRACUT_ARGS": "--hostonly-mode strict"}
    ),
    "omitsystemd": Variant("no systemd", {"TEST_DRACUT_ARGS": "--omit systemd"}, SLOW),
    "zfs": Variant("zfs", {"TEST_CONTAINER_COMMAND": "export TEST_FSTYPE=zfs"}),
}


@dataclasses.dataclass(frozen=True)
class Test:
    """The CI configuration of a test."""

    number: str
    variants: tuple[str, ...] = ()
    timeouts: dict[str, int] = dataclasses.field(default_factory=dict)


@dataclasses.dataclass(frozen=True)
class Skip:
    """Do not run a test, or only not on some architectures or variants."""

    test: str
    architectures: frozenset[str]
    variants: frozenset[str]

    def matches(self, test: str, arch: str, variant: str | None) -> bool:
        """Return whether the given job is skipped."""
        return (
            test == self.test
            and (not self.architectures or arch in self.architectures)
            and (not self.variants or variant in self.variants)
        )


@dataclasses.dataclass(frozen=True)
class Inputs:
    """The inputs of daily.yml."""

    container: str
    variants: tuple[str, ...] = ()
    skip: tuple[Skip, ...] = ()
    architectures: tuple[str, ...] = tuple(ARCHITECTURES)


def parse_timeouts(value: str) -> dict[str, int]:
    """Parse "amd=20 arm=60"."""
    timeouts = {}
    for item in value.split():
        arch, _, minutes = item.partition("=")
        if arch not in ARCHITECTURES or not minutes.isdigit():
            raise ValueError(f"invalid timeout '{item}'")
        timeouts[arch] = int(minutes)
    return timeouts


def read_tests() -> dict[str, Test]:
    """Read the CI configuration of each test from its test.sh."""
    tests = {}
    errors = []
    for test_sh in sorted(TESTS_DIR.glob("TEST-*/test.sh")):
        number = test_sh.parent.name.split("-")[1]
        content = test_sh.read_text("utf-8")
        variants: tuple[str, ...] = ()
        timeouts: dict[str, int] = {}
        for key, value in re.findall(r"^# CI (\S+): (.*)$", content, re.MULTILINE):
            if key == "variants":
                variants = tuple(value.split())
                for variant in variants:
                    if variant not in VARIANTS:
                        errors.append(f"{test_sh}: unknown variant '{variant}'")
            elif key == "timeout":
                try:
                    timeouts = parse_timeouts(value)
                except ValueError as error:
                    errors.append(f"{test_sh}: {error}")
            else:
                errors.append(f"{test_sh}: unknown line '# CI {key}:'")
        tests[number] = Test(number, variants, timeouts)
    if errors:
        raise ValueError("\n".join(errors))
    return tests


def parse_skip(value: str) -> tuple[Skip, ...]:
    """Parse the skip input: tests and optional qualifiers on each line."""
    skip = []
    for line in value.splitlines():
        words = line.split("#", 1)[0].split()
        tests = [w for w in words if w.isdigit()]
        qualifiers = frozenset(w for w in words if not w.isdigit())
        if words and not tests:
            raise ValueError(f"skip line without a test: '{line.strip()}'")
        for test in tests:
            skip.append(
                Skip(
                    test,
                    frozenset(q for q in qualifiers if q in ARCHITECTURES),
                    frozenset(q for q in qualifiers if q not in ARCHITECTURES),
                )
            )
    return tuple(skip)


def make_inputs(
    container: str, variants: str = "", skip: str = "", architectures: str = ""
) -> Inputs:
    """Return the Inputs for the string inputs of daily.yml."""
    return Inputs(
        container,
        tuple(variants.split()),
        parse_skip(skip),
        tuple(architectures.split()) or tuple(ARCHITECTURES),
    )


def check_inputs(inputs: Inputs, tests: dict[str, Test]) -> None:
    """Fail on inputs that do not match the tests."""
    errors = []
    if not inputs.container:
        errors.append("no container")
    for variant in inputs.variants:
        if variant not in VARIANTS:
            errors.append(f"unknown variant '{variant}'")
    for arch in inputs.architectures:
        if arch not in ARCHITECTURES:
            errors.append(f"unknown architecture '{arch}'")
    for skip in inputs.skip:
        if skip.test not in tests:
            errors.append(f"skips test {skip.test}, which does not exist")
            continue
        for arch in sorted(skip.architectures - set(inputs.architectures)):
            errors.append(f"skips test {skip.test} on {arch}, which it does not run")
        for variant in sorted(skip.variants):
            if variant not in inputs.variants:
                errors.append(f"skips test {skip.test} with {variant}, not enabled")
            elif variant not in tests[skip.test].variants:
                errors.append(f"skips test {skip.test} with {variant}, not declared")
    if errors:
        raise ValueError("\n".join(f"{inputs.container}: {e}" for e in errors))


def matrix(inputs: Inputs, tests: dict[str, Test]) -> list[dict[str, object]]:
    """Return the job matrix of a container."""
    check_inputs(inputs, tests)
    jobs: list[dict[str, object]] = []
    for arch_tag in inputs.architectures:
        arch = ARCHITECTURES[arch_tag]
        for test in tests.values():
            names = [v for v in inputs.variants if v in test.variants]
            for name in [None, *names]:
                if any(s.matches(test.number, arch_tag, name) for s in inputs.skip):
                    continue
                variant = VARIANTS[name] if name else None
                timeout = max(
                    arch.timeout,
                    test.timeouts.get(arch_tag, 0),
                    variant.timeouts.get(arch_tag, 0) if variant else 0,
                )
                description = f" with {variant.description}" if variant else ""
                jobs.append(
                    {
                        "name": f"{test.number}{description} on {arch_tag}",
                        "test": test.number,
                        "runner": arch.runner,
                        "timeout": timeout,
                        "env": variant.env if variant else {},
                    }
                )
    if len(jobs) > MAX_JOBS:
        raise ValueError(
            f"{inputs.container}: {len(jobs)} jobs exceed the limit of {MAX_JOBS}"
        )
    return jobs


def read_caller(workflow: pathlib.Path) -> dict[str, str] | None:
    """Return the inputs a workflow passes to daily.yml, or None.

    This only understands the plain and literal block (|) scalars that the
    daily workflows use, to get along without a YAML parser.
    """
    lines = workflow.read_text("utf-8").splitlines()
    uses = [
        i for i, line in enumerate(lines) if line.strip() == f"uses: {DAILY_WORKFLOW}"
    ]
    if not uses:
        return None
    inputs: dict[str, str] = {}
    rest = lines[uses[0] + 1 :]
    if not rest or rest[0].strip() != "with:":
        return inputs
    indent = len(rest[0]) - len(rest[0].lstrip())
    key, key_indent = "", 0
    for line in rest[1:]:
        line_indent = len(line) - len(line.lstrip())
        if line.strip() and line_indent <= indent:
            break
        if line.strip().startswith("#") and (not key or line_indent <= key_indent):
            continue
        match = re.match(rf"^ {{{indent + 1},}}([\w-]+):(.*)$", line)
        if match and (not key or line_indent <= key_indent):
            key, key_indent = match.group(1), line_indent
            value = match.group(2).strip()
            if value in ("|", "|-"):
                inputs[key] = ""
            elif value.startswith(("|", ">", "[", "{", "&", "*", "!")):
                raise ValueError(f"{workflow}: unsupported value of '{key}'")
            else:
                value = re.sub(r"(^|\s+)#.*$", "", value)
                inputs[key] = value.strip("'\"")
        elif key:
            inputs[key] += line.strip() + "\n"
    return inputs


def workflow_inputs(workflow: pathlib.Path) -> Inputs | None:
    """Return the Inputs of a daily workflow, or None if it is not one."""
    inputs = read_caller(workflow)
    if inputs is None:
        return None
    unknown = inputs.keys() - {"container", "variants", "skip", "architectures"}
    if unknown:
        raise ValueError(f"{workflow}: unknown inputs {', '.join(sorted(unknown))}")
    result = make_inputs(**inputs)
    expected = f"daily-{result.container.replace(':', '-')}.yml"
    if workflow.name != expected:
        raise ValueError(f"{workflow}: should be named {expected}")
    return result


def check() -> None:
    """Check the tests and all daily workflows."""
    tests = read_tests()
    errors = []
    for workflow in sorted(WORKFLOWS_DIR.glob("daily-*.yml")):
        try:
            inputs = workflow_inputs(workflow)
            if inputs:
                matrix(inputs, tests)
        except ValueError as error:
            errors.append(str(error))
    if errors:
        raise ValueError("\n".join(errors))


def print_matrix(inputs: Inputs) -> None:
    """Print the job matrix of a container as JSON."""
    include = matrix(inputs, read_tests())
    print(json.dumps({"include": include}, separators=(",", ":")))


def main() -> int:
    """Print the job matrix of a container, or check the configuration."""
    parser = argparse.ArgumentParser(
        description=__doc__.splitlines()[0],
        formatter_class=argparse.RawDescriptionHelpFormatter,
        epilog="""examples:
  check the tests and all daily workflows, like the lint workflow does:
    .github/ci_matrix.py --check

  print the jobs of a daily workflow:
    .github/ci_matrix.py --workflow .github/workflows/daily-fedora-latest.yml

  print the jobs of a container with the given inputs, like daily.yml does:
    .github/ci_matrix.py --container ubuntu:rolling \\
        --variants "hostonlystrict omitsystemd" --architectures amd \\
        --skip "83  # cpio is not installed"
""",
    )
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument(
        "-c",
        "--check",
        action="store_true",
        help="check the tests and all daily workflows",
    )
    mode.add_argument(
        "-w",
        "--workflow",
        type=pathlib.Path,
        help="print the job matrix of the given daily workflow",
    )
    mode.add_argument(
        "--container",
        help="print the job matrix of this container, e.g. fedora:latest,"
        " with the inputs given by --variants, --skip and --architectures",
    )
    parser.add_argument(
        "--variants",
        default="",
        help="space separated list of the variants to run, known variants: "
        + ", ".join(sorted(VARIANTS))
        + " (default: none)",
    )
    parser.add_argument(
        "--skip",
        default="",
        help="the tests not to run, one skip per line:"
        " test numbers, optionally architectures and variants, '# reason'",
    )
    parser.add_argument(
        "--architectures",
        default="",
        help="space separated list of the architectures to run on, known"
        " architectures: " + ", ".join(ARCHITECTURES) + " (default: all)",
    )
    args = parser.parse_args()
    workflow = args.workflow.resolve() if args.workflow else None
    os.chdir(pathlib.Path(__file__).resolve().parent.parent)

    try:
        if args.check:
            check()
        elif workflow:
            inputs = workflow_inputs(workflow)
            if inputs is None:
                raise ValueError(f"{args.workflow}: does not call daily.yml")
            print_matrix(inputs)
        else:
            print_matrix(
                make_inputs(
                    args.container, args.variants, args.skip, args.architectures
                )
            )
    except ValueError as error:
        print(error, file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
