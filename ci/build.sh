#!/bin/sh
# Build the ready-made microphone module. Used by ci/run.sh; also runs on a
# FreeBSD machine:   ./ci/build.sh OUTDIR
# Needs kernel sources (SYSDIR, default /usr/src/sys) matching the running kernel.
set -eu
R=$(cd "$(dirname "$0")/.." && pwd)
mkdir -p "${1:?usage: $0 OUTDIR}"
OUT=$(cd "$1" && pwd)
SYSDIR=${SYSDIR:-/usr/src/sys}
MIC_REPO=${MIC_REPO:-https://github.com/execstart/nextbsd-kernel-extensions-audio}
W=$(mktemp -d); trap 'rm -rf "$W"' EXIT
P=$W/files; mkdir -p "$P" "$W/micobj"

want=$(uname -K)
have=$(awk '$1 == "#define" && $2 == "__FreeBSD_version" { print $3 }' "$SYSDIR/sys/param.h")
[ "$want" = "$have" ] || { echo "kernel is $want but $SYSDIR is $have" >&2; exit 1; }

echo "== microphone"
git clone -q --depth 1 -b tigerlake "$MIC_REPO" "$W/mic"
env MAKEOBJDIR="$W/micobj" make -C "$W/mic/snd_hda_dsp" SYSDIR="$SYSDIR"
cp "$W/micobj/snd_hda_dsp.ko" "$P/"

{
	echo "kernel=$want"
	echo "arch=$(uname -p)"
	echo "release=$(freebsd-version -k)"
	echo "commit=$(git -C "$R" rev-parse HEAD 2>/dev/null || echo unknown)"
	echo "microphone_commit=$(git -C "$W/mic" rev-parse HEAD)"
} >"$P/MANIFEST"
n=prebuilt-$want-$(uname -p).tar.gz
tar -C "$P" -czf "$OUT/$n" .
(cd "$OUT" && sha256 -q "$n" >"$n.sha256")
echo "built $OUT/$n"
