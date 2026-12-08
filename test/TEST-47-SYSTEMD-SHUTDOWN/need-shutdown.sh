#!/bin/sh
# request dracut-shutdown.service to restore the initramfs on shutdown
mkdir -p /run/initramfs
: > /run/initramfs/.need_shutdown
