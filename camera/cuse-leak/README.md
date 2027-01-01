# cuse server reference leak (FreeBSD 15.1-RELEASE-p8)

Opening /dev/videoN while webcamd (or any cuse server, e.g. virtual_oss) is exiting leaks a
reference; the server then stays in state D/E (wchan "W") forever and blocks suspend.
Fixed upstream by d83e42234f76 (upstream-d83e42234f76.patch), not in 15.1.

Build and install with `../../repair/install.sh camera-fix`, or by hand: copy
`/usr/src/sys/fs/cuse/cuse.c` here, apply the patch with `patch -p4`, run `make`.

Installed as /boot/modules/cuse_slab.ko with cuse_slab_load="YES" in /boot/loader.conf.
The stock /boot/kernel/cuse.ko is untouched. Rebuilt and retired by slab-repair (camera-fix).
stress.py DEV ROUNDS (as root) recreates the race. Do not run it on the stock module.

Remove: doas sysrc -f /boot/loader.conf -x cuse_slab_load; doas rm /boot/modules/cuse_slab.ko; reboot.
