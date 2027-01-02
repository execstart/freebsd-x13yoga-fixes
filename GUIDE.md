# Setting up this desktop, step by step

For a ThinkPad X13 Yoga Gen 2 with FreeBSD 15.1-RELEASE and KDE Plasma 6.8
(Wayland). Follow it from the top. Skip anything you don't need.

**How `setup.sh` works**

    ./setup.sh list                  # what there is
    ./setup.sh check                 # what is in place, changes nothing
    ./setup.sh -n install NAME       # show the commands, run nothing
    ./setup.sh install NAME          # do it
    ./setup.sh undo NAME             # take it out again

Use `-n` first and read what it will do.

**What "tested" means here:** the fixes work on the original laptop. This
guide and `setup.sh` have **not** been run on a fresh installation.

## Ready-made files

GitHub Actions builds the microphone, tablet mode, webcam, keyboard, clipboard,
KRDC, NFS, system monitor and S0ix kernel files (the `prebuilt` release). `setup.sh` and
`slab-repair` use one only if it was built for exactly your package or kernel
versions, and compile otherwise. The KDE programs therefore only match while
your packages are the same as the last build's; it runs weekly (Sunday morning,
Indonesian time) and whenever a fix changes. The checksum catches a broken
download, not a tampered release, and these files are installed as root.
To always compile: `NO_PREBUILT=1 ./setup.sh install NAME`.
Kernel sources are still needed, because drivers are rebuilt after upgrades.

## 0. Before you start

- A working Plasma Wayland session, your user in group `wheel`, and `doas`
  set up (`/usr/local/etc/doas.conf`).
- FreeBSD sources in `/usr/src` that match your kernel (drivers need them).
- A boot environment to fall back to: `doas bectl create before-setup`.
  It does not cover your home folder, so copy `~/.config` too.

      pkg install git
      git clone https://github.com/execstart/freebsd-x13yoga-fixes
      cd freebsd-x13yoga-fixes

## 1. Base system

    ./setup.sh install packages system

Then set your hostname and Wi-Fi yourself (see
`dotfiles/system/etc/rc.conf.sample`) and reboot.
Check: `./setup.sh check packages system`.

### Boot loader tuning and logo (optional)

    ./setup.sh install boot

Installs `/boot/loader.conf.d/tuning.conf` (short boot delay, quiet boot, graphics
and Wi-Fi power settings, YubiKey keyboard quirks) and the logo shown in the
boot menu. These are tuned for this laptop, so read the file first. If a boot
goes wrong, pick your old boot environment; `/boot` is part of it.

## 2. Drivers

| Problem | Command | Check | Notes |
|---|---|---|---|
| Internal microphone is silent | `./setup.sh install microphone` | record something | Loads nothing until you start it. A fault can hang the machine |
| Fold into tablet does nothing | `./setup.sh install tablet-mode` | `sysctl dev.yogatablet.0.tablet` while folded shows 1 | |
| Screen does not turn with the tablet | `./setup.sh install auto-rotation` | fold and turn it | Needs `tablet-mode`. Reboot first if that was installed before auto-rotation existed |
| No keyboard in tablet mode | `./setup.sh install keyboard` | fold, tap a text field | Log out and in |
| Webcam dead after sleep, sleep hangs | `./setup.sh install webcam` | sleep, then open a camera app | Reboot afterwards |

## 3. Desktop and theme

    ./setup.sh install theme

This clones [slab-kde](https://github.com/execstart/slab-kde) (branch
`freebsd`) and runs its installer. It asks before replacing your panels.
Read its `freebsd/LIMITATIONS.md`.

Terminal and login font: download Maple Mono NF CN from
<https://github.com/subframe7536/maple-font/releases> and unpack it into
`~/.local/share/fonts/`, then run `fc-cache`.

## 4. Your settings and gestures

    ./setup.sh install dotfiles gestures

Files you already have are saved under `~/.local/state/dotfiles-backup/`. Log out and in.
Check: three fingers up opens the Overview.
Only if gestures are dead after some logins:

    ./setup.sh install gesture-reload

## 5. Fixes and workarounds

| Problem | Command | Check |
|---|---|---|
| Sound stays on speakers with headphones in | `./setup.sh install headphone-jack` | plug and unplug |
| Sleep takes minutes, Wi-Fi dead after | `./setup.sh install wifi-suspend` | sleep and wake |
| Lock screen shows while going to sleep | `./setup.sh install screen-off` | screen goes dark at once |
| External monitor ignored | `./setup.sh install hdmi` (see below) | plug a monitor in |
| Clipboard dead after sleep | `./setup.sh install clipboard` | copy after waking |
| KRDC crashes after disconnect | `./setup.sh install krdc` | disconnect, click the button |
| No `nfs://` in Dolphin | `./setup.sh install nfs` | open an `nfs://` address |
| Wrong disk and memory figures | `./setup.sh install system-monitor` | open System Monitor |
| Some KDE admin pages show wrong characters | `./setup.sh install root-helper-lang` | |
| Linux apps slow (drawn on CPU) | `./setup.sh install linux-gpu` | start the app with `GDK_BACKEND=x11` |

The clipboard, KRDC, NFS and system monitor fixes use a ready-made build when
your package versions match; otherwise they download KDE source and compile it.

**External monitor:** first build libudev-devd 0.7.0 with
`display/hdmi-hotplug/drm-minor.patch` (for example through the
`devel/libudev-devd` port), then
`LIBUDEV=/path/to/libudev.so.0.0.0 ./setup.sh install hdmi`.
Skip it if your libudev-devd is newer than 0.7.0 and already detects monitors.

**Face unlock (optional):** `./setup.sh install face-unlock`. It covers the
lock screen only; your password keeps working. It asks before switching on.

**Computers without S3 sleep (S0ix only):** `./setup.sh install s0ix` adds a
second kernel that can sleep. Read [power/s0ix/README.md](power/s0ix/README.md)
first; it has the trial start and the sleep test. Not needed on a ThinkPad X13
Yoga Gen 2 with the sleep setting in its BIOS on "Linux" (S3).

**Telegram audio:** manual, see `audio/telegram-pipewire/README.md`.

**NFS share at boot:** see `dotfiles/system/etc/auto_nfs.sample`.

## 6. Keep it working

Fixes installed in steps 2 and 5 are watched by `slab-repair`, which puts
them back after an upgrade. The microphone driver rebuilds itself at boot.
The S0ix kernel is made again right after `pkg upgrade` brings a new kernel or
graphics driver; a notice appears when it is ready for the next restart.

    doas slab-repair status

To move to a newer 15.x release: `slab-upgrade check`, then
`slab-upgrade upgrade 15.N` and, after the reboot, `slab-upgrade after`
(installed by `dotfiles`). It has not been used for a real upgrade yet.

## 7. If something goes wrong

| Symptom | Look at |
|---|---|
| A compiled fix failed | `/var/db/slab-repair/NAME.log` |
| No sound after the microphone driver | at the loader prompt: `set snd_hda_dsp.disable=1` |
| A new S0ix kernel does not start | restart; the one before it is used. All kernels are under "Kernel" in the start menu |
| System does not boot right | pick your old boot environment in the loader menu |
| Desktop settings are wrong | `./setup.sh undo dotfiles` |
