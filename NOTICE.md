# Licences

Each patch or modified source is a derivative of its upstream project and is
offered under that project's licence. See the SPDX headers upstream.

| Part | Upstream |
|---|---|
| `security/face-unlock/freebsd.patch` | Gaze (GPL-3.0-or-later) |
| `input/on-screen-keyboard/src` | wvkbd (GPL-3.0, see `LICENSE` there) |
| `kde-apps/*` | KRDC, KGuiAddons, KIO Extras, KSystemStats (KDE licences, per file) |
| `dotfiles/system/boot/lua`, `boot/images` | FreeBSD loader script (BSD-2-Clause). The BSD Daemon is copyright Marshall Kirk McKusick; the licence here does not cover the drawing |
| `camera/cuse-leak` | FreeBSD (BSD) |
| `display/hdmi-hotplug/drm-minor.patch` | libudev-devd |
| `power/s0ix/patches/0*`, `power/s0ix/acpi_spmc` | FreeBSD (BSD-2-Clause) |
| `power/s0ix/patches/drm-*` | drm-kmod (MIT for the i915 files) |

The original scripts and drivers here are under the BSD 2-Clause licence in
`LICENSE`. That licence does not replace the upstream licences above.
