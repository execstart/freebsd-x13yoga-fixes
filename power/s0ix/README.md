# S0ix sleep for FreeBSD 15.1

For computers whose firmware has no normal sleep (S3), only "modern standby" (S0ix). FreeBSD 15.1 cannot
sleep on those. This adds a second kernel that can. The normal kernel in `/boot/kernel` is not changed.

**Status:** tested on one computer, a ThinkPad X13 Yoga Gen 2 (Intel i5-1145G7). It slept and woke up reliably
from the KDE menu, by the power button and by the lid, and used about 1 W asleep (1.5 to 1.9% of its battery per
hour). It does not reach the very deepest level (PC10) there. AMD processors are untested.

## Install

Every command here needs `doas` or `sudo`, except the first one of "from the repository".

1. `./setup.sh check` in this folder shows if the computer can use it. It installs nothing.
2. Install it. Nothing starts it yet.
   - **From the repository:** `./setup.sh install s0ix` in the top folder, as your own user. It downloads a
     ready-made build if one fits, else it builds the kernel, which took about 6 minutes on the laptop above.
     Needs the sources in `/usr/src` (package `FreeBSD-src-sys`).
   - **From a ready-made package** (`freebsd-s0ix-VERSION.tar.xz`): `./setup.sh install`.
3. `./setup.sh try`, then restart. This uses the new kernel for one restart only.
4. Check that Wi-Fi, sound and the screen work. Save your work.
5. `./setup.sh test` sleeps for 2 minutes and wakes up by itself. `./setup.sh test 20` with the charger
   unplugged measures the battery use.
6. If all is well: `./setup.sh keep`.

After that, the sleep button and the sleep entry of your desktop work as usual. A button press or opening the
lid wakes the computer.

If it does not wake up: hold the power button for 10 seconds. Before `keep`, it then starts the normal kernel again.

To remove everything: `./setup.sh undo`. While the S0ix kernel is running, it needs a restart and a second `undo`.

## Updates

Installed from the repository, this needs no attention:

- When `pkg upgrade` brings a new FreeBSD kernel or graphics driver, `slab-repair` makes the S0ix kernel again in
  the background and shows a notice when it is ready for the next restart.
- You can restart before that. The S0ix kernel has its own copy of the graphics driver, so it keeps working.
- A new kernel gets one trial start. If that fails, the next start uses the kernel before it, and that one stays.
- After an upgrade to another FreeBSD release, the normal kernel is used until a new S0ix kernel is ready.
- If a change no longer fits a new version, a notice says so. The log is `/var/db/slab-repair/s0ix-kernel.log`.

Limits:

- `freebsd-update` (systems without base packages) skips the kernel while the S0ix kernel runs. Start the normal
  one first: it is under "Kernel" in the start menu. Not tested.
- Installed from a ready-made package, nothing updates it. `./setup.sh status` tells you when it is behind.

## Good to know

- To sleep when the lid closes, without a desktop that does it: put `hw.acpi.lid_switch_state=S3` in
  `/etc/sysctl.conf`. On this kernel, "S3" means the new sleep.
- With the lid open, any event from the firmware ends the sleep, for example plugging in the charger.
- Sleep requests in the first 15 seconds after waking up are ignored.
- The start menu lists all kernels under "Kernel": `kernel` is the normal one, `kernel.s0ix.old` the S0ix kernel
  before the current one.
- Intel graphics: the changed `i915kms.ko` is made for `drm-66-kmod`. With a driver it does not fit, it is left
  out, and sleep uses more power.

## What is inside

| File | What it is |
|---|---|
| `patches/0001` | Kernel: sleep by idling the processors instead of S3 |
| `patches/0002` | `ig4`: touchpad and touchscreen work after waking up |
| `patches/drm-0001`, `drm-0002` | `i915kms`: graphics power saving during sleep, HDMI sound after it |
| `acpi_spmc/` | Driver that tells the firmware that the computer sleeps, from FreeBSD main |
| `build.sh` | Builds the kernel and these drivers into a folder, for `setup.sh install DIR` |
| `s0ix-boot` | Picks the kernel for the next restart |
| `rc.d/s0ix` | Service for every start. If the firmware offers normal sleep (S3), it uses that instead |
| `pkg-trigger.ucl` | Makes `pkg` call `s0ix-boot` when the kernel or a driver changed |
| `tools/` | The programs that `setup.sh` uses for checking and testing |
