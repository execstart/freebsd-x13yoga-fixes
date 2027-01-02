# FreeBSD fixes for the ThinkPad X13 Yoga Gen 2

Hardware and system fixes used on FreeBSD 15.1-RELEASE with KDE Plasma 6.8.4.
The desktop theme is in [slab-kde](https://github.com/execstart/slab-kde), branch `freebsd`.
Patches are tied to the versions named; check them before using on others.

**Start with [GUIDE.md](GUIDE.md)**, which goes through everything in order.

| Folder | Fixes |
|---|---|
| `audio/headphone-switch` | Sound stays on speakers with headphones in |
| `audio/telegram-pipewire` | Telegram audio bypasses PipeWire |
| `camera/cuse-leak` | webcamd wedges and blocks suspend |
| `camera/webcam-resume` | Webcam dead after suspend |
| `display/hdmi-hotplug` | External monitor not detected |
| `display/screen-off-on-suspend` | Screen stays on while suspending |
| `input/tablet-mode` | Tablet mode |
| `input/auto-rotation` | Screen does not rotate in tablet mode |
| `input/on-screen-keyboard` | Keyboard for tablet mode |
| `input/gesture-reload` | Touchpad gestures dead after login |
| `kde-apps/clipboard-after-resume` | Clipboard stops after suspend |
| `kde-apps/krdc-disconnect` | KRDC crash |
| `kde-apps/nfs-in-dolphin` | No `nfs://` support |
| `kde-apps/system-monitor` | Wrong disk and memory figures |
| `linux-apps/gpu-acceleration` | Linux apps draw on the CPU |
| `network/wifi-suspend` | Slow suspend, dead Wi-Fi |
| `power/s0ix` | No sleep at all on computers without S3 (S0ix only) |
| `security/face-unlock` | Face unlock on the lock screen |
| `repair` | Reapplies fixes after upgrades |

The internal microphone driver is in
[its own repository](https://github.com/execstart/nextbsd-kernel-extensions-audio/blob/tigerlake/FREEBSD.md),
branch `tigerlake`.
Read a fix's README before installing it. Use at your own risk.
