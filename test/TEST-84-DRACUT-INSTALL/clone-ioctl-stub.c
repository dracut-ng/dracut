/* SPDX-License-Identifier: GPL-2.0-or-later */
/*
 * LD_PRELOAD helper for TEST-84-DRACUT-INSTALL.
 *
 * Intercepts BTRFS_IOC_CLONE so the clone_file() path can be forced on any
 * host filesystem. DRACUT_TEST_CLONE selects the result:
 *   1 - return success (without doing anything)
 *   0 - fail with EOPNOTSUPP
 */

#define _GNU_SOURCE
#include <dlfcn.h>
#include <errno.h>
#include <stdarg.h>
#include <stdlib.h>
#include <sys/ioctl.h>

#undef BTRFS_IOCTL_MAGIC
#define BTRFS_IOCTL_MAGIC 0x94
#undef BTRFS_IOC_CLONE
#define BTRFS_IOC_CLONE _IOW(BTRFS_IOCTL_MAGIC, 9, int)

#ifdef __GLIBC__
typedef unsigned long ioctl_request_t;
#else
typedef int ioctl_request_t;
#endif

int ioctl(int fd, ioctl_request_t request, ...)
{
        va_list ap;
        unsigned long arg;
        int (*real_ioctl)(int, ioctl_request_t, ...);
        const char *clone_mode;

        if (request == (ioctl_request_t) BTRFS_IOC_CLONE) {
                clone_mode = getenv("DRACUT_TEST_CLONE");
                if (clone_mode && clone_mode[0] == '1' && clone_mode[1] == '\0')
                        return 0;
                errno = EOPNOTSUPP;
                return -1;
        }

        real_ioctl = dlsym(RTLD_NEXT, "ioctl");
        if (!real_ioctl) {
                errno = ENOSYS;
                return -1;
        }

        va_start(ap, request);
        arg = va_arg(ap, unsigned long);
        va_end(ap);

        return real_ioctl(fd, request, arg);
}
