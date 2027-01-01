#!/bin/sh
# Install the self-repair service for the fixes you name. Run as your own user.
#   ./repair/install.sh FIX...
# Fixes: krdc kguiaddons ksystemstats kio-nfs root-helper-lang keyboard
#        face-unlock camera-fix tablet-mode wifi-suspend hdmi-hotplug
#        screen-off-sleep webcam-sleep headphone-jack
# face-unlock needs security/face-unlock/fetch.sh run first.
# hdmi-hotplug needs LIBUDEV=/path/to/patched/libudev.so.0.0.0
# DESTDIR=dir only stages the files there, for checking.
set -eu
R=$(cd "$(dirname "$0")/.." && pwd)
[ $# -gt 0 ] || { sed -n '2,10p' "$0"; exit 2; }
[ "$(id -u)" != 0 ] || { echo "run as your own user, not root" >&2; exit 1; }
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
mkdir -p "$T/patches" "$T/src" "$T/webcam" "$T/screen" "$T/udev" "$T/wifi" "$T/jack"
tree() { mkdir -p "$2"; tar -C "$1" --exclude ./target --exclude .git --exclude '*.o' -cf - . | tar -C "$2" -xf -; }
list=
for f in "$@"; do
	case $f in
	krdc) cp "$R/kde-apps/krdc-disconnect/fix-disconnect-crash.patch" "$T/patches/krdc.patch" ;;
	kguiaddons) cp "$R/kde-apps/clipboard-after-resume/fix-clipboard-thread.patch" "$T/patches/kguiaddons.patch" ;;
	kio-nfs) cp "$R/kde-apps/nfs-in-dolphin/freebsd-nfs.patch" "$T/patches/kio-nfs.patch" ;;
	ksystemstats) cp "$R"/kde-apps/system-monitor/patches/*.diff "$T/patches/" ;;
	root-helper-lang) ;;
	keyboard) tree "$R/input/on-screen-keyboard/src" "$T/src/wvkbd-kde/src" ;;
	face-unlock)
		[ -d "$R/security/face-unlock/src" ] || { echo "run security/face-unlock/fetch.sh first" >&2; exit 1; }
		tree "$R/security/face-unlock/src" "$T/src/gaze" ;;
	camera-fix)
		mkdir -p "$T/src/cuse"; cp "$R/camera/cuse-leak/Makefile" "$T/src/cuse/"
		cp "$R/camera/cuse-leak/upstream-d83e42234f76.patch" "$T/patches/cuse.patch" ;;
	tablet-mode)
		mkdir -p "$T/src/yogatablet"
		cp "$R/input/tablet-mode/yogatablet.c" "$R/input/tablet-mode/Makefile" "$T/src/yogatablet/" ;;
	wifi-suspend) cp "$R/network/wifi-suspend/iwlwifi_fix" "$T/wifi/" ;;
	hdmi-hotplug)
		[ -f "${LIBUDEV:-}" ] || { echo "set LIBUDEV to the patched library" >&2; exit 1; }
		cp "$LIBUDEV" "$T/udev/libudev.so.0.0.0" ;;
	screen-off-sleep) cp "$R/display/screen-off-on-suspend/slab_screen.rc" "$T/screen/" ;;
	webcam-sleep) for n in slab-webcam slab-camera-wait webcam-ir.conf; do cp "$R/camera/webcam-resume/$n" "$T/webcam/"; done ;;
	headphone-jack)
		sed "s/@USER@/$(id -un)/g" "$R/audio/headphone-switch/snd-autoswitch.sh" >"$T/jack/snd-autoswitch.sh"
		cp "$R/audio/headphone-switch/snd-autoswitch.conf" "$T/jack/" ;;
	*) echo "unknown fix: $f" >&2; exit 2 ;;
	esac
	list="$list${list:+, }\"$f\""
done
printf '{"user": "%s", "fixes": [%s]}\n' "$(id -un)" "$list" >"$T/conf"

D=${DESTDIR:-}
if [ -n "$D" ]; then as=; else as=doas; fi
S=$D/usr/local/share/slab-repair
$as mkdir -p "$D/usr/local/etc/rc.d" "$D/usr/local/sbin"
$as install -m 644 "$T/conf" "$D/usr/local/etc/slab-repair.conf"
rm "$T/conf"
$as rm -rf "$S"; $as mkdir -p "$S"
$as cp -R "$T/patches" "$T/src" "$T/webcam" "$T/screen" "$T/udev" "$T/wifi" "$T/jack" "$S/"
$as chmod -R go+rX,go-w "$S"
$as install -m 555 "$R/repair/slab-repair" "$D/usr/local/sbin/slab-repair"
$as install -m 555 "$R/repair/slab_repair.rc" "$D/usr/local/etc/rc.d/slab_repair"
[ -z "$D" ] || { echo "staged in $D"; exit 0; }
doas chown -R root:wheel "$S"
doas sysrc slab_repair_enable=YES >/dev/null
mkdir -p "$HOME/.local/bin" "$HOME/.config/autostart"
install -m 755 "$R/repair/slab-repair-notify" "$HOME/.local/bin/"
printf '[Desktop Entry]\nType=Application\nName=Self-repair notices\nExec=%s/.local/bin/slab-repair-notify\n' "$HOME" \
    >"$HOME/.config/autostart/slab-repair-notify.desktop"
echo "installed. Check with: doas slab-repair status"
