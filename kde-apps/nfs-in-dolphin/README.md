# `nfs://` links in Dolphin

Builds the NFS KIO worker that the FreeBSD package leaves out. Apply with `patch -p0` to the kio-extras 26.12.0 source, then build the `kio_nfs` target.

`repair/install.sh` can build and install it, and rebuild it after upgrades.
