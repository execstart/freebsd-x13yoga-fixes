#!/bin/sh
# Put the patched Gaze source in ./src.
set -eu
cd "$(dirname "$0")"
[ ! -e src ] || { echo "src already exists"; exit 1; }
git clone --depth 1 --branch v0.7.0 https://github.com/GunduLabs/gaze.git src
[ "$(git -C src rev-parse --short=7 HEAD)" = 4e03029 ] || { echo "v0.7.0 is not the commit this patch was made for"; exit 1; }
git -C src apply ../freebsd.patch
