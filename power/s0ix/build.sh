#!/bin/sh
# build.sh: make the S0ix kernel and its three drivers.  Installs nothing.
#   build.sh SYS DRM OUT
# SYS  kernel sources of this FreeBSD version, normally /usr/src/sys (not changed)
# DRM  archive with the sources of the installed graphics driver, or "-" for none
# OUT  new folder for the results.  If only the graphics driver cannot be built,
#      it is left out and OUT/problem says why.
# Works in the current folder, which needs about 1 GB.  JOBS=n limits the processors used.
set -eu
[ $# = 3 ] || { sed -n '2,8s/^# \{0,1\}//p' "$0"; exit 2; }
D=$(cd "$(dirname "$0")" && pwd); W=$(pwd); SYS=$1; DRM=$2; OUT=$3
n=${JOBS:-$(($(sysctl -n hw.ncpu) - 1))}; [ "$n" -ge 1 ] || n=1
export __MAKE_CONF=/dev/null SRCCONF=/dev/null SRC_ENV_CONF=/dev/null
unset MAKEFLAGS MFLAGS MAKEOBJDIR MAKEOBJDIRPREFIX 2>/dev/null || true
# Apply a patch, or skip it if this FreeBSD version already has the change.
apply() {	# folder patch
	if patch -d "$1" -C -f -s -p1 -i "$2" >/dev/null 2>&1; then patch -d "$1" -f -s -p1 -i "$2"
	elif patch -d "$1" -C -R -f -s -p1 -i "$2" >/dev/null 2>&1; then echo "already there: ${2##*/}"
	else echo "the change ${2##*/} does not fit this version" >&2; return 1; fi
}
echo "== sources"
mkdir -p "$OUT" "$W/obj"
cp -R "$SYS" "$W/sys"
find "$W/sys" \( -name '*.orig' -o -name '*.rej' \) -delete
for p in "$D"/patches/0*.patch; do apply "$W" "$p"; done
printf 'include GENERIC\nident S0IX\n' >"$W/sys/amd64/conf/S0IX"
echo "== kernel"
(cd "$W/sys/amd64/conf" && config -d "$W/obj" -s "$W/sys" S0IX)
# Keep the paths of this computer out of the files.
map="-ffile-prefix-map=$W/sys=/usr/src/sys -ffile-prefix-map=$W=/usr/obj/s0ix"
(cd "$W/obj" && make -j"$n" SRCTOP="$W" NO_MODULES=yes depend && make -j"$n" SRCTOP="$W" NO_MODULES=yes kernel)
cp "$W/obj/kernel" "$OUT/"
module() {	# name folder
	echo "== $1"; mkdir -p "$W/mod-$1"
	(cd "$2" && env MAKEOBJDIR="$W/mod-$1" CFLAGS="-O2 -pipe $map" \
	    make -j"$n" SYSDIR="$W/sys" SRCTOP="$W" KERNBUILDDIR="$W/obj" DEBUG_FLAGS=)
	cp "$W/mod-$1/$1.ko" "$OUT/"
}
cp -R "$D/acpi_spmc" "$W/acpi_spmc"
module acpi_spmc "$W/acpi_spmc"
module ig4 "$W/sys/modules/i2c/controllers/ichiic"
graphics() {
	echo "== i915kms"
	mkdir "$W/drm" "$W/drmobj"
	tar -C "$W/drm" --strip-components 1 -xf "$DRM" || return 1
	for p in "$D"/patches/drm-*.patch; do apply "$W/drm" "$p" || return 1; done
	(cd "$W/drm" && export MAKEOBJDIRPREFIX="$W/drmobj" CFLAGS="-O2 -pipe -ffile-prefix-map=$W/drm=drm-kmod $map" &&
	    make obj SYSDIR="$W/sys" KMODS=i915 && make -j"$n" SYSDIR="$W/sys" KMODS=i915 DEBUG_FLAGS=) || return 1
	cp "$(find "$W/drmobj" -name i915kms.ko)" "$OUT/"
}
if [ "$DRM" != - ]; then
	graphics || { rm -f "$OUT/i915kms.ko"; echo "the graphics driver change does not fit this driver version" >"$OUT/problem"; }
fi
v() { sed -n "s/^$1=\"\(.*\)\"/\1/p" "$W/sys/conf/newvers.sh"; }
echo "$(v REVISION)-$(v BRANCH)" >"$OUT/version"
echo "== done"
