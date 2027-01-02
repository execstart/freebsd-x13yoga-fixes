#!/bin/sh
# Add fixes to (or remove them from) the self-repair service. Run as your own user.
#   ./repair/install.sh FIX...            add
#   ./repair/install.sh --remove FIX...   stop repairing these
# Fixes: krdc kguiaddons ksystemstats kio-nfs root-helper-lang keyboard
#        face-unlock camera-fix tablet-mode wifi-suspend hdmi-hotplug
#        screen-off-sleep webcam-sleep headphone-jack auto-rotation s0ix-kernel
# face-unlock needs security/face-unlock/fetch.sh run first.
# hdmi-hotplug needs LIBUDEV=/path/to/patched/libudev.so.0.0.0 the first time.
# headphone-jack: SPEAKER_SINK=name uses your own speaker filter sink.
# DESTDIR=dir only stages the files there, for checking.
set -eu
R=$(cd "$(dirname "$0")/.." && pwd)
remove=
if [ "${1:-}" = --remove ]; then remove=1; shift; fi
[ $# -gt 0 ] || { sed -n '2,12p' "$0"; exit 2; }
D=${DESTDIR:-}
[ "$(id -u)" != 0 ] || [ -n "$D" ] || { echo "run as your own user, not root" >&2; exit 1; }
if [ -n "$D" ]; then as=; else as=doas; fi
S=$D/usr/local/share/slab-repair
C=$D/usr/local/etc/slab-repair.conf

if [ -f "$D/usr/local/sbin/slab-repair" ] && [ ! -f "$C" ]; then
	echo "Another slab-repair, not installed from this repository, is already here." >&2
	echo "Leaving it alone." >&2
	exit 1
fi
old=
[ ! -f "$C" ] || old=$(python3 -I -c 'import json,sys; print(" ".join(json.load(open(sys.argv[1]))["fixes"]))' "$C")
want=
if [ -n "$remove" ]; then
	for f in $old; do case " $* " in *" $f "*) ;; *) want="$want $f" ;; esac; done
else
	want=$old
	for f in "$@"; do case " $want " in *" $f "*) ;; *) want="$want $f" ;; esac; done
fi

T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
mkdir -p "$T/patches" "$T/src" "$T/webcam" "$T/screen" "$T/udev" "$T/wifi" "$T/jack" "$T/sensors"
tree() { mkdir -p "$2"; tar -C "$1" --exclude ./target --exclude .git --exclude '*.o' -cf - . | tar -C "$2" -xf -; }
list=
for f in $want; do
	case $f in
	krdc) cp "$R/kde-apps/krdc-disconnect/fix-disconnect-crash.patch" "$T/patches/krdc.patch" ;;
	kguiaddons) cp "$R/kde-apps/clipboard-after-resume/fix-clipboard-thread.patch" "$T/patches/kguiaddons.patch" ;;
	kio-nfs) cp "$R/kde-apps/nfs-in-dolphin/freebsd-nfs.patch" "$T/patches/kio-nfs.patch" ;;
	ksystemstats) cp "$R"/kde-apps/system-monitor/patches/*.diff "$T/patches/" ;;
	root-helper-lang) ;;
	keyboard) tree "$R/input/on-screen-keyboard/src" "$T/src/wvkbd-kde/src" ;;
	face-unlock)
		g=$R/security/face-unlock/src
		[ -d "$g" ] || g=$S/src/gaze
		[ -d "$g" ] || { echo "run security/face-unlock/fetch.sh first" >&2; exit 1; }
		tree "$g" "$T/src/gaze" ;;
	camera-fix)
		mkdir -p "$T/src/cuse"; cp "$R/camera/cuse-leak/Makefile" "$T/src/cuse/"
		cp "$R/camera/cuse-leak/upstream-d83e42234f76.patch" "$T/patches/cuse.patch" ;;
	tablet-mode)
		mkdir -p "$T/src/yogatablet"
		cp "$R/input/tablet-mode/yogatablet.c" "$R/input/tablet-mode/Makefile" "$T/src/yogatablet/" ;;
	s0ix-kernel) tree "$R/power/s0ix" "$T/src/s0ix" ;;
	auto-rotation) for n in ish.py hidparse.py sensor-proxy.py net.hadess.SensorProxy.conf yoga_sensors.rc; do cp "$R/input/auto-rotation/$n" "$T/sensors/"; done ;;
	wifi-suspend) cp "$R/network/wifi-suspend/iwlwifi_fix" "$T/wifi/" ;;
	hdmi-hotplug)
		u=${LIBUDEV:-$S/udev/libudev.so.0.0.0}
		[ -f "$u" ] || { echo "set LIBUDEV to the patched library" >&2; exit 1; }
		cp "$u" "$T/udev/libudev.so.0.0.0" ;;
	screen-off-sleep) cp "$R/display/screen-off-on-suspend/slab_screen.rc" "$T/screen/" ;;
	webcam-sleep) for n in slab-webcam slab-camera-wait webcam-ir.conf; do cp "$R/camera/webcam-resume/$n" "$T/webcam/"; done ;;
	headphone-jack)
		sink=${SPEAKER_SINK:-}
		[ -n "$sink" ] || sink=$(sed -n 's/^SPEAKER_SINK=\([^ ]*\).*/\1/p' "$D/usr/local/sbin/snd-autoswitch.sh" 2>/dev/null || true)
		sed -e "s/@USER@/$(id -un)/g" -e "s/^SPEAKER_SINK=[^ ]*/SPEAKER_SINK=${sink:-pcm0.play}/" \
		    "$R/audio/headphone-switch/snd-autoswitch.sh" >"$T/jack/snd-autoswitch.sh"
		cp "$R/audio/headphone-switch/snd-autoswitch.conf" "$T/jack/" ;;
	*) echo "unknown fix: $f" >&2; exit 2 ;;
	esac
	list="$list${list:+, }\"$f\""
done
# NO_PREBUILT=1 means compile, now and at later boots
prebuilt=true
[ -z "${NO_PREBUILT:-}" ] || prebuilt=false
! grep -qs '"prebuilt": false' "$C" || prebuilt=false
printf '{"user": "%s", "fixes": [%s], "prebuilt": %s}\n' "$(id -un)" "$list" "$prebuilt" >"$T/conf"

$as mkdir -p "$D/usr/local/etc/rc.d" "$D/usr/local/sbin"
$as install -m 644 "$T/conf" "$C"
rm "$T/conf"
$as rm -rf "$S"; $as mkdir -p "$S"
$as cp -R "$T/patches" "$T/src" "$T/webcam" "$T/screen" "$T/udev" "$T/wifi" "$T/jack" "$T/sensors" "$S/"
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
