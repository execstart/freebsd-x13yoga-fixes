#!/bin/sh
# Everything GitHub Actions does inside its FreeBSD virtual machine. It changes
# the system (packages, /usr/src, /usr/local): only for a throwaway machine.
set -eux
[ "${CI:-}" = true ] || { echo "only for the CI virtual machine" >&2; exit 1; }
R=$(cd "$(dirname "$0")/.." && pwd)

# the same "latest" packages the laptop uses
mkdir -p /usr/local/etc/pkg/repos
echo 'FreeBSD-ports: { url: "pkg+https://pkg.FreeBSD.org/${ABI}/latest" }' >/usr/local/etc/pkg/repos/latest.conf
echo 'FreeBSD-ports-kmods: { url: "pkg+https://pkg.FreeBSD.org/${ABI}/kmods_latest_${VERSION_MINOR}" }' >>/usr/local/etc/pkg/repos/latest.conf
pkg update -f
pkg upgrade -y
pkg install -y $(grep -v '^#' "$R/ci/packages.txt")

rm -rf /usr/src
git clone -q --depth 1 --filter=blob:none --sparse -b releng/15.1 https://git.freebsd.org/src.git /usr/src
git -C /usr/src sparse-checkout set sys
git config --global --add safe.directory "$R"

cd "$R"
sh ci/build.sh out

# the fixes slab-repair builds, made with slab-repair itself
items="krdc kguiaddons kio-nfs ksystemstats keyboard camera-fix tablet-mode s0ix-kernel"
st=$(mktemp -d)
DESTDIR=$st sh repair/install.sh $items
mkdir -p /usr/local/share /usr/local/etc
cp -R "$st/usr/local/share/slab-repair" /usr/local/share/
cp "$st/usr/local/etc/slab-repair.conf" /usr/local/etc/
chmod -R go+rX /usr/local/share/slab-repair
for i in $items; do
	python3 -I repair/slab-repair export "$R/out" $i || { tail -n 25 /var/db/slab-repair/$i.log; exit 1; }
done
