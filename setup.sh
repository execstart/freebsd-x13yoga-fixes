#!/bin/sh
# Set up this laptop's FreeBSD desktop one piece at a time. See GUIDE.md.
#   ./setup.sh list                 what there is
#   ./setup.sh check [NAME...]      what is in place (changes nothing)
#   ./setup.sh -n install NAME...   print the commands, run nothing
#   ./setup.sh install NAME...      do it
#   ./setup.sh [-n] undo NAME...    take it out again
# Run as your own user, inside your Plasma session.
set -eu
R=$(cd "$(dirname "$0")" && pwd)
W=${SETUP_SRC:-$HOME/Projects}   # where other repositories are cloned and built
DRY=
ITEMS="packages system boot dotfiles theme gestures gesture-reload microphone headphone-jack
tablet-mode auto-rotation keyboard webcam wifi-suspend screen-off hdmi face-unlock
krdc clipboard nfs system-monitor root-helper-lang linux-gpu s0ix"

run() { echo "+ $*"; [ -n "$DRY" ] || "$@"; }
say() { printf '\n== %s\n' "$*"; }
die() { echo "setup: $*" >&2; exit 1; }
ask() { [ -n "$DRY" ] && return 0; printf '%s [y/N] ' "$1"; read -r a; [ "$a" = y ]; }
# Before a file is first replaced, save it (or note that there was none). The
# copies live outside the config folders, so no program reads them.
B=$HOME/.local/state/dotfiles-backup
keep() {
	[ ! -e "$B$1" ] && [ ! -e "$B$1.none" ] || return 0
	run mkdir -p "$B${1%/*}"
	if [ -e "$1" ]; then run cp -p "$1" "$B$1"; else run touch "$B$1.none"; fi
}
# restore FILE [doas]: only touches files that setup.sh replaced or created
restore() {
	if [ -e "$B$1" ]; then run ${2:-} cp "$B$1" "$1"; run rm -f "$B$1"
	elif [ -e "$B$1.none" ]; then run ${2:-} rm -f "$1"; run rm -f "$B$1.none"
	fi
}
# Ready-made files from the GitHub release, used when the kernel version matches.
# NO_PREBUILT=1 compiles instead.
URL=${PREBUILT_URL:-https://github.com/execstart/freebsd-x13yoga-fixes/releases/download/prebuilt}
PB=
prebuilt() { # file: sets PB to a folder holding it, or fails
	[ -z "${NO_PREBUILT:-}" ] || return 1
	if [ -n "$DRY" ]; then echo "+ use $1 from $URL if the kernel matches, else compile"; return 1; fi
	if [ -z "$PB" ]; then
		d=$(mktemp -d); n=prebuilt-$(uname -K)-$(uname -p).tar.gz
		if fetch -q -o "$d/$n" "$URL/$n" && fetch -q -o "$d/sum" "$URL/$n.sha256" &&
		    [ "$(sha256 -q "$d/$n")" = "$(cat "$d/sum")" ] && tar -C "$d" -xzf "$d/$n" &&
		    grep -qx "kernel=$(uname -K)" "$d/MANIFEST"; then
			PB=$d
		else
			rm -rf "$d"; echo "no ready-made files for this kernel, compiling"; return 1
		fi
	fi
	[ -f "$PB/$1" ]
}
trap '[ -z "$PB" ] || rm -rf "$PB"' EXIT
# slab-repair downloads a ready-made build when one matches, else compiles
repair_add() { run sh "$R/repair/install.sh" "$@"; run doas slab-repair; }
repaired() { grep -qs "\"$1\"" /usr/local/etc/slab-repair.conf /var/db/slab-repair/state.json; }
repair_del() { run sh "$R/repair/install.sh" --remove "$@"; }
# file from the repository, @HOME@ filled in
place() { # source target mode
	keep "$2"
	echo "+ install $2"
	[ -n "$DRY" ] || { mkdir -p "${2%/*}"; sed "s|@HOME@|$HOME|g" "$1" >"$2"; chmod "$3" "$2"; }
}
home_files() { (cd "$R/dotfiles/home" && find . -type f | sed 's|^\./||'); }
pkgs() { grep -v '^#' "$R/dotfiles/packages.txt"; }
SYSFILES="/etc/sysctl.conf /etc/devfs.rules /usr/local/etc/X11/xorg.conf.d/30-touchpad.conf /usr/local/etc/sddm.conf.d/10-wayland.conf"

# ---- packages
check_packages() { for p in $(pkgs); do pkg info -e "$p" || { echo "missing package: $p"; return 1; }; done; }
install_packages() { run doas pkg install -y $(pkgs); }
undo_packages() { echo "Packages are left installed; remove single ones with: doas pkg delete NAME"; }

# ---- system settings
check_system() { for f in $SYSFILES; do cmp -s "$R/dotfiles/system$f" "$f" || { echo "differs: $f"; return 1; }; done; }
install_system() {
	for f in $SYSFILES; do keep "$f"; run doas mkdir -p "${f%/*}"; run doas install -m 644 "$R/dotfiles/system$f" "$f"; done
	keep /boot/loader.conf
	grep '=' "$R/dotfiles/system/boot/loader.conf" | while IFS='=' read -r k v; do
		v=${v#\"}; run doas sysrc -f /boot/loader.conf "$k=${v%\"}"
	done
	keep /etc/rc.conf
	grep -vE '^(#|hostname=|ifconfig_|kld_list=)' "$R/dotfiles/system/etc/rc.conf.sample" | while IFS='=' read -r k v; do
		v=${v#\"}; run doas sysrc "$k=${v%\"}"
	done
	for m in $(sed -n 's/^kld_list="\(.*\)"/\1/p' "$R/dotfiles/system/etc/rc.conf.sample"); do
		case " $(sysrc -n kld_list 2>/dev/null) " in *" $m "*) ;; *) run doas sysrc "kld_list+=$m" ;; esac
	done
	for g in $(grep -v '^#' "$R/dotfiles/system/groups.txt"); do run doas pw groupmod "$g" -m "$(id -un)"; done
	echo "Set your hostname and Wi-Fi yourself, then reboot."
}
undo_system() {
	echo "rc.conf and loader.conf go back as they were before 'install system',"
	echo "so enable lines added by fixes installed later are lost too."
	for f in $SYSFILES /boot/loader.conf /etc/rc.conf; do restore "$f" doas; done
}

# ---- loader tuning and boot logo
BOOTFILES="/boot/loader.conf.d/tuning.conf /boot/lua/gfx-beastie-right.lua /boot/images/beastie-right.png"
check_boot() { for f in $BOOTFILES; do cmp -s "$R/dotfiles/system$f" "$f" || { echo "differs: $f"; return 1; }; done; }
install_boot() {
	for f in $BOOTFILES; do keep "$f"; run doas mkdir -p "${f%/*}"; run doas install -m 644 "$R/dotfiles/system$f" "$f"; done
	echo "Takes effect at the next boot."
}
undo_boot() { for f in $BOOTFILES; do restore "$f" doas; done; }

# ---- your settings
check_dotfiles() {
	home_files | while read -r f; do
		sed "s|@HOME@|$HOME|g" "$R/dotfiles/home/$f" | cmp -s - "$HOME/$f" || { echo "differs: ~/$f"; exit 1; }
	done
}
install_dotfiles() {
	home_files | while read -r f; do
		case $f in .local/bin/*) m=755 ;; *) m=644 ;; esac
		place "$R/dotfiles/home/$f" "$HOME/$f" $m
	done
}
undo_dotfiles() { home_files | while read -r f; do restore "$HOME/$f"; done; }

# ---- theme (its own repository)
check_theme() { [ -x "$HOME/.local/bin/slab-theme" ]; }
install_theme() {
	[ -d "$W/slab-kde" ] || run git clone -b freebsd https://github.com/execstart/slab-kde "$W/slab-kde"
	t=$W/slab-kde/freebsd/install.sh
	run sh "$t" packages files build
	run sh "$t" system theme
	if ask "Replace ALL your panels with the Slab layout?"; then run sh "$t" panels; run sh "$t" dock menuicon; fi
}
undo_theme() { echo "The theme has no undo script. Use your boot environment and ~/.config backup, or pick another Global Theme."; }

# ---- touchpad gestures (InputActions, built from source)
IA=$W/inputactions-kwin
check_gestures() { [ -e /usr/local/lib/qt6/plugins/kwin/effects/plugins/kwin_gestures.so ]; }
install_gestures() {
	run doas pkg install -y cmake kf6-extra-cmake-modules qt6-tools plasma6-kwin yaml-cpp libevdev evdev-proto
	[ -d "$IA" ] || run git clone https://github.com/InputActions/kwin "$IA"
	run git -C "$IA" submodule update --init --recursive
	run cp "$R/input/gestures/evdev-compat.h" "$IA/evdev-compat.h"
	run cmake -S "$IA" -B "$IA/build" -DCMAKE_INSTALL_PREFIX=/usr/local \
	    "-DCMAKE_CXX_FLAGS=-I/usr/local/include -include $IA/evdev-compat.h -D_GLIBCXX_TXN_SAFE_DYN= -D_GLIBCXX_NOTHROW=noexcept -D_GLIBCXX_NOEXCEPT=noexcept -D_GLIBCXX_USE_NOEXCEPT=noexcept" \
	    -DCMAKE_EXE_LINKER_FLAGS=-L/usr/local/lib -DCMAKE_SHARED_LINKER_FLAGS=-L/usr/local/lib \
	    -DCMAKE_MODULE_LINKER_FLAGS=-L/usr/local/lib
	run cmake --build "$IA/build" -j"$(sysctl -n hw.ncpu)"
	run doas cmake --install "$IA/build"
	run kwriteconfig6 --file kwinrc --group Plugins --key kwin_gesturesEnabled true
	echo "Log out and in. Gestures are read from ~/.config/inputactions/config.yaml (in 'dotfiles')."
}
undo_gestures() {
	[ -n "$DRY" ] || [ -f "$IA/build/install_manifest.txt" ] || die "no install list in $IA/build"
	run kwriteconfig6 --file kwinrc --group Plugins --key kwin_gesturesEnabled false
	[ ! -f "$IA/build/install_manifest.txt" ] ||
	    while read -r f || [ -n "$f" ]; do run doas rm -f "$f"; done <"$IA/build/install_manifest.txt"
}
GR=$HOME/.config/autostart/inputactions-reload.desktop
check_gesture_reload() { [ -f "$GR" ]; }
install_gesture_reload() {
	place "$R/input/gesture-reload/inputactions-reload" "$HOME/.local/bin/inputactions-reload" 755
	place "$R/input/gesture-reload/inputactions-reload.desktop" "$GR" 644
}
undo_gesture_reload() { restore "$GR"; restore "$HOME/.local/bin/inputactions-reload"; }

# ---- microphone (its own repository)
MIC=$W/snd_sof-tigerlake
check_microphone() { [ -f /boot/modules/snd_hda_dsp.ko ]; }
install_microphone() {
	[ -d "$MIC" ] || run git clone -b tigerlake https://github.com/execstart/nextbsd-kernel-extensions-audio "$MIC"
	if prebuilt snd_hda_dsp.ko && grep -q PREBUILT "$MIC/snd_hda_dsp/install.sh"; then
		run doas env "PREBUILT=$PB/snd_hda_dsp.ko" sh "$MIC/snd_hda_dsp/install.sh"
	else
		run doas sh "$MIC/snd_hda_dsp/install.sh"
	fi
	echo "Not loaded yet. Close audio programs, then: doas service snd_hda_dsp onestart"
	echo "If it works: doas sysrc snd_hda_dsp_enable=YES"
}
undo_microphone() { run doas sh "$MIC/snd_hda_dsp/uninstall.sh"; }

# ---- fixes the self-repair service installs and keeps
check_headphone_jack() { [ -f /usr/local/etc/devd/snd-autoswitch.conf ]; }
install_headphone_jack() { repair_add headphone-jack; }
undo_headphone_jack() {
	repair_del headphone-jack
	run doas rm -f /usr/local/sbin/snd-autoswitch.sh /usr/local/etc/devd/snd-autoswitch.conf
	run doas service devd restart
}
check_tablet_mode() { [ -f /boot/modules/yogatablet.ko ]; }
install_tablet_mode() {
	repair_add tablet-mode
	case " $(sysrc -n kld_list 2>/dev/null) " in *" yogatablet "*) ;; *) run doas sysrc kld_list+=yogatablet ;; esac
	run doas kldload -n yogatablet
}
undo_tablet_mode() {
	repair_del tablet-mode
	run doas sysrc kld_list-=yogatablet
	run doas rm -f /boot/modules/yogatablet.ko
	echo "Reboot to unload it."
}
check_auto_rotation() { [ -f /usr/local/etc/rc.d/yoga_sensors ] && [ -f /usr/local/libexec/yoga-sensors/sensor-proxy.py ]; }
install_auto_rotation() {
	check_tablet_mode || [ -n "$DRY" ] || die "install tablet-mode first"
	v=$(python3 -I -c 'import sys; print("%d%d" % sys.version_info[:2])')
	run doas pkg install -y "py$v-pygobject"
	repair_add auto-rotation
	run doas sysrc yoga_sensors_enable=YES
	run doas service yoga_sensors start
	[ -n "$DRY" ] || [ -e /dev/ish0 ] || echo "An older tablet driver is loaded. Reboot to start auto-rotation."
}
undo_auto_rotation() {
	repair_del auto-rotation
	run doas service yoga_sensors onestop || true
	run doas sysrc -x yoga_sensors_enable
	run doas rm -rf /usr/local/libexec/yoga-sensors
	run doas rm -f /usr/local/etc/rc.d/yoga_sensors /usr/local/etc/dbus-1/system.d/net.hadess.SensorProxy.conf
}
KB=$R/input/on-screen-keyboard
check_keyboard() { [ -x "$HOME/.local/bin/wvkbd-kde" ] && [ -f "$HOME/.config/autostart/tablet-keyboard.desktop" ]; }
install_keyboard() {
	repair_add keyboard
	place "$KB/tablet-keyboard.sh" "$HOME/.local/bin/tablet-keyboard.sh" 755
	place "$KB/src/slab-osk" "$HOME/.local/bin/slab-osk" 755
	place "$KB/tablet-keyboard.desktop" "$HOME/.config/autostart/tablet-keyboard.desktop" 644
}
undo_keyboard() {
	repair_del keyboard
	for f in .local/bin/tablet-keyboard.sh .local/bin/slab-osk .config/autostart/tablet-keyboard.desktop; do restore "$HOME/$f"; done
	run rm -f "$HOME/.local/bin/wvkbd-kde" "$HOME/.local/bin/wvkbd-handle"
}
check_webcam() { [ -f /usr/local/etc/devd/webcam-ir.conf ] && [ -f /boot/modules/cuse_slab.ko ]; }
install_webcam() {
	run doas mkdir -p /usr/local/libexec
	run doas sysrc webcamd_enable=YES
	repair_add camera-fix webcam-sleep
	echo "Reboot to switch to the fixed cuse module."
}
undo_webcam() {
	repair_del camera-fix webcam-sleep
	run doas sysrc -f /boot/loader.conf -x cuse_slab_load
	run doas rm -f /boot/modules/cuse_slab.ko /usr/local/etc/devd/webcam-ir.conf \
	    /usr/local/libexec/slab-webcam /usr/local/libexec/slab-camera-wait
	echo "Reboot to finish."
}
check_wifi_suspend() { [ -f /usr/local/etc/rc.d/iwlwifi_fix ]; }
install_wifi_suspend() { repair_add wifi-suspend; run doas sysrc iwlwifi_fix_enable=YES; }
undo_wifi_suspend() { repair_del wifi-suspend; run doas sysrc -x iwlwifi_fix_enable; run doas rm -f /usr/local/etc/rc.d/iwlwifi_fix; }
check_screen_off() { [ -f /usr/local/etc/rc.d/slab_screen ]; }
install_screen_off() { repair_add screen-off-sleep; }
undo_screen_off() { repair_del screen-off-sleep; run doas rm -f /usr/local/etc/rc.d/slab_screen; }
check_hdmi() { grep -q drm_minor /usr/local/lib/libudev.so.0.0.0; }
install_hdmi() {
	check_hdmi && { echo "libudev already has the fix"; return 0; }
	[ -n "${LIBUDEV:-}" ] || [ -n "$DRY" ] || die "build the patched library first (GUIDE.md), then: LIBUDEV=/path ./setup.sh install hdmi"
	repair_add hdmi-hotplug
}
undo_hdmi() { repair_del hdmi-hotplug; run sh "$R/display/hdmi-hotplug/install.sh" --restore; }

check_face_unlock() { [ -x /usr/local/libexec/gazed ] && [ -f /usr/local/etc/pam.d/kde-face ]; }
install_face_unlock() {
	F=$R/security/face-unlock
	run doas pkg install -y rust onnxruntime gstreamer1-plugins-v4l2 gstreamer1-plugins-good opencv tpm2-tss llvm19 libinotify pkgconf
	[ -d "$F/src" ] || run sh "$F/fetch.sh"
	run doas mkdir -p /usr/local/libexec /usr/local/lib/security /usr/local/etc/gaze /usr/local/etc/pam.d
	repair_add face-unlock
	[ -n "$DRY" ] || [ -x /usr/local/libexec/gazed ] || die "the build failed; see /var/db/slab-repair/face-unlock.log"
	run doas install -m 555 "$F/gazed.rc" /usr/local/etc/rc.d/gazed
	[ -f /usr/local/etc/gaze/config.toml ] || run doas install -m 644 "$F/config.toml" /usr/local/etc/gaze/config.toml
	run doas install -m 644 "$F/src/packaging/config/com.gundulabs.Gaze.conf" /usr/local/etc/dbus-1/system.d/
	run doas install -m 644 "$F/src/packaging/config/com.gundulabs.gaze.policy" /usr/local/share/polkit-1/actions/
	run doas service dbus reload
	run doas sysrc gazed_enable=YES
	run doas service gazed start
	echo "Now enroll:  doas gaze add-face    and test:  gaze test"
	if ask "Did the test recognise you? Turn on face unlock for the lock screen?"; then
		run doas install -m 644 "$F/kde-face.pam" /usr/local/etc/pam.d/kde-face
		run kwriteconfig6 --file kscreenlockerrc --group Authenticators --key Face true
	fi
}
undo_face_unlock() {
	run doas rm -f /usr/local/etc/pam.d/kde-face
	run kwriteconfig6 --file kscreenlockerrc --group Authenticators --key Face --delete
	repair_del face-unlock
	run doas service gazed onestop || true
	run doas sysrc -x gazed_enable || true
	run doas rm -f /usr/local/etc/rc.d/gazed /usr/local/libexec/gazed /usr/local/bin/gaze /usr/local/lib/security/pam_gaze.so
}

check_krdc() { repaired krdc; }
install_krdc() { repair_add krdc; }
undo_krdc() { repair_del krdc; run doas pkg install -fy krdc; }
check_clipboard() { repaired kguiaddons; }
install_clipboard() { repair_add kguiaddons; }
undo_clipboard() { repair_del kguiaddons; run doas pkg install -fy kf6-kguiaddons; }
check_nfs() { [ -f /usr/local/lib/qt6/plugins/kf6/kio/nfs.so ]; }
install_nfs() { repair_add kio-nfs; }
undo_nfs() { repair_del kio-nfs; run doas rm -f /usr/local/lib/qt6/plugins/kf6/kio/nfs.so; }
check_system_monitor() { repaired ksystemstats; }
install_system_monitor() {
	repair_add ksystemstats
	for p in overview history; do
		place "$R/kde-apps/system-monitor/$p.page" "$HOME/.local/share/plasma-systemmonitor/$p.page" 644
	done
}
undo_system_monitor() {
	repair_del ksystemstats; run doas pkg install -fy plasma6-ksystemstats
	for p in overview history; do restore "$HOME/.local/share/plasma-systemmonitor/$p.page"; done
}
check_root_helper_lang() { grep -qs "LANG=" /usr/local/share/dbus-1/system-services/org.kde.powerdevil.backlighthelper.service; }
install_root_helper_lang() { repair_add root-helper-lang; }
undo_root_helper_lang() { repair_del root-helper-lang; echo "Reinstall the affected Plasma packages with pkg install -f to revert."; }
check_linux_gpu() { [ -f /usr/local/etc/rc.d/linsysfs_drm ]; }
install_linux_gpu() {
	run doas install -m 555 "$R/linux-apps/gpu-acceleration/linsysfs_drm" /usr/local/etc/rc.d/linsysfs_drm
	run doas sysrc linux_enable=YES linsysfs_drm_enable=YES
	run doas service linux start
	run doas service linsysfs_drm start
}
undo_linux_gpu() {
	run doas service linsysfs_drm stop
	run doas sysrc -x linsysfs_drm_enable
	run doas rm -f /usr/local/etc/rc.d/linsysfs_drm
}

# ---- sleep without S3: a second kernel (see power/s0ix/README.md)
S0IX=$R/power/s0ix/setup.sh
check_s0ix() { [ -f /boot/kernel.s0ix/kernel ] && [ -f /boot/loader.conf.d/s0ix.conf ]; }
install_s0ix() {
	run doas sh "$S0IX" check || [ -n "$DRY" ] || die "this computer cannot use it"
	run sh "$R/repair/install.sh" s0ix-kernel
	echo "Without a ready-made build, this builds a kernel: 6 minutes on the original laptop."
	run doas slab-repair build --retry s0ix-kernel
	[ -n "$DRY" ] || check_s0ix || die "the build failed; see /var/db/slab-repair/s0ix-kernel.log"
	echo "Now read power/s0ix/README.md from step 3:  doas $S0IX try   and restart"
}
undo_s0ix() { repair_del s0ix-kernel; run doas sh "$S0IX" undo; }

usage() { sed -n '2,8p' "$0"; exit 2; }
[ "${1:-}" != -n ] || { DRY=1; shift; }
[ $# -gt 0 ] || usage
cmd=$1; shift
[ "$(id -u)" != 0 ] || die "run as your own user, not root"
for n in "$@"; do
	case " $(echo $ITEMS) " in *" $n "*) ;; *) die "no such item: $n (see ./setup.sh list)" ;; esac
done
case $cmd in
list) for n in $ITEMS; do echo "$n"; done ;;
check)
	[ $# -gt 0 ] || set -- $ITEMS
	for n in "$@"; do
		if check_$(echo "$n" | tr - _) >/dev/null 2>&1; then echo "in place      $n"; else echo "not in place  $n"; fi
	done ;;
install|undo)
	[ $# -gt 0 ] || usage
	for n in "$@"; do say "$cmd $n"; "${cmd}_$(echo "$n" | tr - _)"; done ;;
*) usage ;;
esac
