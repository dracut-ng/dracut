# Dracut tests

The "Dracut Developer Guidelines" page in the main documentation has a
section that explains how to use these tests:
https://dracut-ng.github.io/dracut/developer/hacking.html#_testsuite

The sources of that documentation are located in the
[doc_site/](/doc_site) folder at the top-level of this repository.

To find what tests are run by GitHub CI and in which configurations,
this is not a bad starting point:

   git grep -C 5 test/ -- .github/workflows/

## Daily CI tests

The daily tests run in one workflow per container,
`.github/workflows/daily-<container>.yml`. Each of them calls the
reusable workflow `.github/workflows/daily.yml` for its container, which
runs every test on amd and arm, minus the tests the container skips.
`.github/ci_matrix.py` computes the list of jobs when the workflow runs.
A container can skip tests on all, or only on some architectures or
variants, and gives the reason in a comment:

    skip: |
        70 71  # the container has no tgtd
        83  # cpio is not installed on Debian/Ubuntu
        60  # https://github.com/dracut-ng/dracut/issues/2522
        48 arm  # https://github.com/dracut-ng/dracut/issues/3021

A test can be run again with a different configuration, a variant, on
the containers that enable that variant with the `variants` input. The
test declares its variants, and a longer timeout if it needs one, with
comment lines right under the shebang of its `test.sh`:

    # CI variants: hostonlystrict omitsystemd
    # CI timeout: amd=20 arm=60

The variants are defined in `.github/ci_matrix.py`. To see which jobs a
container runs:

    .github/ci_matrix.py --workflow .github/workflows/daily-fedora-latest.yml

To add a container, add a `daily-<container>.yml` workflow like the
existing ones.

The lint workflow runs `.github/ci_matrix.py --check`. It fails on an
unknown variant or a malformed line in a `test.sh`, and on a daily
workflow that skips a test that does not exist, or that it does not run
anyway, so a stale skip does not linger.

## Numbering

The tests are grouped by topic and use following numbering schema:

* 10-19: core modules
* 20-29: multiple boot drives
* 30-39: live boot
* 40-49: systemd
* 60-69: basic networking (NFS)
* 70-79: advanced networking (iSCSI, NBD)
* 80-89: Dracut binaries
