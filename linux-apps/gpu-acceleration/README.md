# GPU acceleration for Linux applications

linsysfs lists the GPU as `card0` only, so Linux Mesa cannot identify
`renderD128` and draws on the CPU. Tested with the LocalSend AppImage.

    doas install -m 555 linsysfs_drm /usr/local/etc/rc.d/
    doas sysrc linsysfs_drm_enable=YES
    doas service linsysfs_drm start

Start the application with `GDK_BACKEND=x11` (on Wayland it still draws in
software). If text goes missing, add `mesa_glthread=false INTEL_DEBUG=noccs,nofc`.

Undo: `doas service linsysfs_drm stop; doas sysrc -x linsysfs_drm_enable; doas rm /usr/local/etc/rc.d/linsysfs_drm`
