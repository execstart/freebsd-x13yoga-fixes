# Tablet mode on the ThinkPad X13 Yoga Gen 2

The embedded controller only tracks the hinge after the host has done a reset
handshake with the Intel sensor hub (8086:a0fc). This module does that and
reports `SW_TABLET_MODE`. It also passes sensor hub messages through `/dev/ish0`
(root only), which `../auto-rotation` uses.

Needs FreeBSD sources. Build: `make`. Install:

    doas install -m 555 yogatablet.ko /boot/modules/
    doas kldxref /boot/modules
    doas sysrc kld_list+=yogatablet
    doas kldload yogatablet

Rebuild after a kernel update.
