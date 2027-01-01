#!/bin/sh
# Install the camera resume fix (run as your user; uses doas).
set -e
cd "$(dirname "$0")"
doas install -o root -g wheel -m 555 slab-webcam slab-camera-wait /usr/local/libexec/
doas install -o root -g wheel -m 644 webcam-ir.conf /usr/local/etc/devd/webcam-ir.conf
doas rm -f /usr/local/etc/rc.d/slab_webcam # old stop-before-suspend step
doas service devd restart >/dev/null
P=/usr/local/etc/pam.d/kde-face
if [ -f $P ] && ! grep -q slab-camera-wait $P; then
	{ printf 'auth\toptional\tpam_exec.so /usr/local/libexec/slab-camera-wait\n'; cat $P; } >kde-face.new
	doas install -o root -g wheel -m 644 kde-face.new $P && rm kde-face.new
fi
