#!/bin/sh
# setup.sh: S0ix sleep (suspend-to-idle) for FreeBSD 15 computers without S3.
#
#   setup.sh check           can this computer use it?  Installs nothing
#   setup.sh install [DIR]   put the kernel (from DIR, made by build.sh) next to the normal one
#   setup.sh try             start it at the next restart only
#   setup.sh test [MINUTES]  sleep, wake up by itself (2 minutes), and report
#   setup.sh keep            start it at every restart
#   setup.sh undo            go back to the normal kernel and remove everything
#   setup.sh status          what is installed and running
#
# Run as root (doas or sudo).  The normal kernel in /boot/kernel is never changed.
set -u
export PATH=/sbin:/bin:/usr/sbin:/usr/bin:/usr/local/sbin:/usr/local/bin
D=$(cd "$(dirname "$0")" && pwd)
K=/boot/kernel.s0ix
CONF=/boot/loader.conf.d/s0ix.conf
RC=/usr/local/etc/rc.d/s0ix
NOW=/var/run/s0ix.installed
HELPER=/usr/local/libexec/s0ix-boot
TRIGGER=/usr/local/share/pkg/triggers/s0ix-kernel.ucl
BOOT=$D/boot

say() { echo "$*"; }
die() { echo "setup.sh: $*" >&2; exit 1; }
running() { [ "$(sysctl -n kern.ident)" = S0IX ]; }
kept() { grep -qsE '^(#keep|kernel=)' "$CONF"; }
release() { v=$(cat "$1" 2>/dev/null); echo "${v%%-*}"; }	# 15.1
here() { v=$(freebsd-version -k); echo "${v%%-*}"; }

# Graphics: our i915kms.ko only fits the same driver version.
intel_graphics() { pciconf -l | grep -qE '^vgapci.*vendor=0x8086'; }
drm_version() { pkg query '%n %v' 2>/dev/null | awk '$1 ~ /^drm-.*-kmod$/ && $1 != "drm-kmod" { print $1 "-" $2; exit }'; }
drm_fits() { case $(drm_version) in "$(cat "$BOOT/drm" 2>/dev/null || echo none)".*) return 0 ;; esac; return 1; }

requirements() {	# prints problems, returns 1 if it cannot work
	bad=0
	[ "$(uname -m)" = amd64 ] || { say "  NO: this needs an amd64 computer."; bad=1; }
	[ ! -f "$BOOT/version" ] || [ "$(release "$BOOT/version")" = "$(here)" ] ||
		{ say "  NO: this kernel is for FreeBSD $(release "$BOOT/version"), and this is $(here)."; bad=1; }
	if ! devinfo -v 2>/dev/null | grep -q PNP0D80 && ! acpidump -t 2>/dev/null | grep -q 'Flags=.*LOW_POWER_S0'; then
		say "  NO: the firmware does not mention S0ix at all."; bad=1
	fi
	return $bad
}

check() {
	kldload -n cpuctl 2>/dev/null
	"$D/tools/s0ix-check"
	say ""
	say "Result"
	requirements || return 1
	case " $(sysctl -n hw.acpi.supported_sleep_state) " in
	*" S3 "*) running || say "  This computer has normal sleep (S3).  Use that; you do not need this package." ;;
	*) say "  No normal sleep (S3) here, so this package is meant for computers like this one." ;;
	esac
	case $(sysctl -n hw.model) in
	*AMD*) say "  AMD processor: not tested.  It probably sleeps, but uses more battery than it should." ;;
	*Intel*) say "  Intel processor: tested on 11th generation (i5-1145G7) only, about 1 W asleep there." ;;
	esac
	if intel_graphics && [ -f "$BOOT/drm" ]; then
		if drm_fits; then say "  Graphics: the changed i915kms fits $(drm_version)."
		else say "  Graphics: no matching i915kms for '$(drm_version)'.  Sleep works, but the graphics chip uses more power."; fi
	fi
	f=$(freebsd-version -k); [ ! -f "$BOOT/version" ] || [ "$f" = "$(cat "$BOOT/version")" ] ||
		say "  Note: built from $(cat "$BOOT/version"), and this computer has $f."
}

install_all() {
	[ $# = 0 ] || BOOT=$1
	[ -f "$BOOT/kernel" ] && [ -f "$BOOT/version" ] || die "no built kernel in $BOOT"
	requirements || die "not installed"
	[ ! -f "$BOOT/SHA256SUMS" ] || (cd "$BOOT" && sha256sum -c --quiet SHA256SUMS) || die "the package is damaged"
	need=$(($(du -sk /boot/kernel | cut -f1) + 102400)); free=$(df -k /boot | awk 'NR == 2 { print $4 }')
	[ "$free" -gt "$need" ] || die "not enough space on /boot: $((need / 1024)) MB needed"
	rm -rf "$K.new" && cp -Rp /boot/kernel "$K.new" || die "could not copy /boot/kernel"
	# The graphics driver is several modules that must match each other, so this
	# kernel gets its own set: a later driver upgrade then cannot break it.
	drm=$(drm_version)
	if [ -n "$drm" ]; then
		for f in $(pkg query %Fp "${drm%-*}" | grep '^/boot/modules/.*\.ko$'); do
			cp -p "$f" "$K.new/" || die "copy failed"
		done
	fi
	install -m 555 "$BOOT/kernel" "$BOOT/ig4.ko" "$BOOT/acpi_spmc.ko" "$K.new/" || die "copy failed"
	if intel_graphics && [ -f "$BOOT/i915kms.ko" ] && drm_fits; then
		install -m 555 "$BOOT/i915kms.ko" "$K.new/" || die "copy failed"
		say "Graphics driver for sleep: installed."
	elif intel_graphics; then
		say "Graphics driver for sleep: left out, it does not fit '$drm'.  Sleep uses more battery."
	fi
	kldxref "$K.new" || die "kldxref failed"
	cp "$BOOT/version" "$K.new/s0ix.version"; echo trial > "$K.new/s0ix.trial"

	mkdir -p "${CONF%/*}" "${RC%/*}" "${HELPER%/*}"
	install -m 555 "$D/s0ix-boot" "$HELPER" && install -m 555 "$D/rc.d/s0ix" "$RC" || die "copy failed"
	if [ -x /usr/local/sbin/slab-repair ]; then
		mkdir -p "${TRIGGER%/*}"; install -m 644 "$D/pkg-trigger.ucl" "$TRIGGER"
	fi
	# While the folders change places, the normal kernel is the one to start.
	"$HELPER" use ""
	if [ -f "$K/kernel" ] && [ ! -f "$K/s0ix.trial" ]; then
		[ -f "$K/s0ix.version" ] || what -qs "$K/kernel" | awk '{ print $2; exit }' > "$K/s0ix.version"
		rm -rf "$K.old" && mv "$K" "$K.old" || die "could not keep the kernel before this one"
	fi
	rm -rf "$K" && mv "$K.new" "$K" || die "could not put $K in place"
	: > "$NOW"
	sysrc -q s0ix_enable=YES >/dev/null
	if kept; then
		# One trial start; s0ix-boot decides after it.
		[ "$(release "$K.old/s0ix.version")" != "$(here)" ] || "$HELPER" use kernel.s0ix.old
		nextboot -k kernel.s0ix >/dev/null || die "nextboot failed"
		say "Updated.  The next restart uses it."
	else
		say "Installed.  Next: setup.sh try, then restart."
	fi
	sync
}

try() {
	[ -f "$K/kernel" ] || die "not installed"
	nextboot -k kernel.s0ix >/dev/null || die "nextboot failed"
	sync
	say "The next restart uses the S0ix kernel, and the one after that the normal kernel again."
}

keep() {
	[ -f "$K/kernel" ] || die "not installed"
	running || die "start it once first: setup.sh try, restart, setup.sh test"
	kept || echo '#keep' >> "$CONF"
	if [ -f "$K/s0ix.trial" ]; then say "The next restart tries the newest kernel first."
	else "$HELPER" use kernel.s0ix; fi
	say "From now on every restart uses the S0ix kernel."
	say "To start the normal one once: choose it under \"Kernel\" in the start menu."
}

test_sleep() {
	running || die "the S0ix kernel is not running: setup.sh try, then restart"
	min=${1:-2}; case $min in *[!0-9]*|"") die "bad number of minutes" ;; esac
	[ "$min" -ge 1 ] && [ "$min" -le 60 ] || die "minutes: 1 to 60"
	kldload -n cpuctl 2>/dev/null
	say "The computer sleeps for $min minute(s) and wakes up by itself.  Do not press anything."
	say "If it is still dark two minutes after that, press the power button once."
	[ "$(sysctl -n hw.acpi.acline 2>/dev/null)" = 0 ] || say "Charger connected: fine, but the battery use is not measured."
	printf 'Save your work now.  Press Enter to start, or Ctrl+C to stop. '
	read -r _ || exit 1
	log=/var/log/s0ix-test.log
	bat=$D/tools/battery-mwh
	[ -x "$bat" ] || { bat=$(mktemp -d)/battery-mwh; cc -o "$bat" "$D/tools/battery-mwh.c" 2>/dev/null; }
	b0=$("$bat" 2>/dev/null | cut -d' ' -f1); t0=$(date +%s)
	HOME=/root "$D/tools/sleep-test" real $((min * 60)) > "$log" 2>&1
	b1=$("$bat" 2>/dev/null | cut -d' ' -f1); t1=$(date +%s)
	sed -n 's/.*acpi0: suspend-to-idle: \(slept.*\)/Result: \1/p' "$log" | tail -1
	sed -n '/^== counters/,/^== busy/p' "$log" | sed '1d;$d'
	if [ "$(sysctl -n hw.acpi.acline 2>/dev/null)" = 0 ] && [ -n "$b0" ] && [ -n "$b1" ]; then
		say "Battery: $((b0 - b1)) mWh in $((t1 - t0)) s, including about half a minute awake."
		[ "$min" -ge 15 ] || say "For a useful battery figure, unplug the charger and use 20 minutes or more."
	fi
	say "Full log: $log"
}

undo() {
	if running; then
		sed -i '' -E '/^(kernel=|#keep)/d' "$CONF" 2>/dev/null
		nextboot -D >/dev/null 2>&1; sync
		say "The next restart uses the normal kernel.  Restart, then run setup.sh undo again to remove the files."
		return
	fi
	nextboot -D >/dev/null 2>&1
	rm -rf "$K" "$K.new" "$K.old" "$CONF" "$RC" "$HELPER" "$TRIGGER"
	sysrc -qx s0ix_enable >/dev/null 2>&1
	sync
	say "Removed.  The normal kernel was never changed."
}

status() {
	[ -f "$K/kernel" ] && say "installed:  $(cat "$K/s0ix.version" 2>/dev/null || echo yes), in $K" || say "installed:  no"
	running && say "running:    yes, $(freebsd-version -r)" || say "running:    no, this is $(sysctl -n kern.ident)"
	kept && say "at restart: always" || say "at restart: only after setup.sh try"
	[ ! -f "$K/s0ix.trial" ] || say "trial:      the installed kernel has not been started yet"
	if running; then
		say "sleep mode: $([ "$(sysctl -n hw.acpi.s2idle)" = 1 ] && echo S0ix || echo "normal (S3)")"
		kldstat -qn acpi_spmc.ko && say "acpi_spmc:  loaded" || say "acpi_spmc:  not loaded"
	fi
	[ -f "$TRIGGER" ] && say "updates:    made again by slab-repair after package upgrades" || say "updates:    by hand"
	f=$(freebsd-version -k); [ ! -f "$K/s0ix.version" ] || [ "$f" = "$(cat "$K/s0ix.version")" ] ||
		say "warning:    made from $(cat "$K/s0ix.version"), the normal kernel is $f"
}

case ${1:-} in check|install|try|test|keep|undo|status) ;; *) sed -n '2,13s/^# \{0,1\}//p' "$0"; exit 2 ;; esac
[ "$(id -u)" = 0 ] || die "run it as root, for example: doas ./setup.sh $*"
case $1 in
check) check ;; install) shift; install_all "$@" ;; try) try ;; test) shift; test_sleep "$@" ;;
keep) keep ;; undo) undo ;; status) status ;;
esac
