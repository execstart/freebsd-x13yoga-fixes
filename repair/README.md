# Self-repair after upgrades

A boot service that puts fixes back when a FreeBSD or KDE upgrade replaces
or breaks them. Quick fixes run before the login screen; compiled ones are
rebuilt in the background. `s0ix-kernel` is also rebuilt right after `pkg upgrade`.

    ./repair/install.sh tablet-mode wifi-suspend   # only the fixes you name
    doas slab-repair status
    doas slab-repair                               # apply now

Undo: `doas sysrc -x slab_repair_enable; doas rm -r /usr/local/share/slab-repair
/usr/local/sbin/slab-repair /usr/local/etc/rc.d/slab_repair /usr/local/etc/slab-repair.conf`
