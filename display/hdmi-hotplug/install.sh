#!/bin/sh
# Install or undo the patched libudev-devd:  ./install.sh PATH/TO/libudev.so.0.0.0 | --restore
# Log out and back in afterwards.
set -eu
L=/usr/local/lib/libudev.so.0.0.0
if [ "${1:-}" = --restore ]; then
	doas install -o root -g wheel -m 755 "$L.before-drm-minor" "$L"
	echo restored; exit 0
fi
[ -f "${1:-}" ] || { echo "usage: $0 PATH/TO/built/libudev.so.0.0.0 | --restore"; exit 2; }
[ "$(pkg query %v libudev-devd)" = 0.7.0 ] || { echo "made for libudev-devd 0.7.0"; exit 1; }
[ -f "$L.before-drm-minor" ] || doas cp -p "$L" "$L.before-drm-minor"
# replace by rename, so running programs keep the old file
doas install -s -o root -g wheel -m 755 "$1" "$L.new"
doas mv "$L.new" "$L"
echo installed
