# Clipboard stops working after suspend

The clipboard thread in kguiaddons 6.33.0 dies in plasmashell. Apply with `patch -p1` to the kguiaddons source.

`repair/install.sh` can build and install it, and rebuild it after upgrades.
