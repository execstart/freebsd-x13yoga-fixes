# Gaze 0.7.0 on FreeBSD 15.1

Upstream: https://github.com/GunduLabs/gaze (tag v0.7.0, GPL-3.0-or-later).
`freebsd.patch` applies with `git apply` in that checkout.

## Build
    ./fetch.sh   # upstream v0.7.0 plus freebsd.patch, into ./src
    cd src
    pkg install rust onnxruntime gstreamer1-plugins-v4l2 gstreamer1-plugins-good opencv tpm2-tss llvm19 libinotify pkgconf
    LIBCLANG_PATH=/usr/local/llvm19/lib cargo build --release -p gazed -p gaze-cli

## Installed
/usr/local/libexec/gazed, /usr/local/bin/gaze, /usr/local/lib/security/pam_gaze.so,
/usr/local/etc/pam.d/kde-face (lock screen only), /usr/local/etc/rc.d/gazed
(gazed_enable=YES, copy in gazed.rc), /usr/local/etc/gaze/config.toml,
/usr/local/etc/dbus-1/system.d/com.gundulabs.Gaze.conf,
/usr/local/share/polkit-1/actions/com.gundulabs.gaze.policy, /var/db/gaze, /var/cache/gaze.
kscreenlockerrc: [Authenticators] Face=true. `pam-test.py SERVICE` tests a PAM service.

## Not done
sudo/SDDM, TPM encryption (templates are plaintext, root-only), lid check, PipeWire preview.

## Turn off face unlock
    doas rm /usr/local/etc/pam.d/kde-face
    kwriteconfig6 --file kscreenlockerrc --group Authenticators --key Face --delete

## Remove
    doas service gazed stop; doas sysrc -x gazed_enable; doas rm -r /usr/local/libexec/gazed /usr/local/bin/gaze /usr/local/etc/gaze \
      /usr/local/etc/dbus-1/system.d/com.gundulabs.Gaze.conf \
      /usr/local/share/polkit-1/actions/com.gundulabs.gaze.policy \
      /usr/local/lib/security/pam_gaze.so /usr/local/etc/pam.d/kde-face /usr/local/etc/rc.d/gazed /var/db/gaze /var/cache/gaze
