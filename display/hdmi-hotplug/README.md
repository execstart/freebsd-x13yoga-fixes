# External HDMI monitor ignored until you switch to a TTY

libudev-devd 0.7.0 gives DRM cards no device type, and KWin only accepts
`drm_minor`, so every hotplug event is dropped. `drm-minor.patch` is upstream
commit 7b907af, made after 0.7.0.

No built library is included. Build libudev-devd 0.7.0 with the patch (for
example by adding it to the `devel/libudev-devd` port's `files/` folder),
then run `./install.sh PATH/TO/libudev.so.0.0.0`. These build steps have not
been tested from this repository.

Undo: `./install.sh --restore`. A `pkg upgrade` of libudev-devd replaces the
library, which is fine if the new version has the commit.
