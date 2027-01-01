# KDE System Monitor on FreeBSD: fixes and custom pages

Make Plasma's System Monitor show correct disk and memory figures, battery cycle count, and extra History graphs on FreeBSD.

**Built and used on:** FreeBSD 15.1-RELEASE (amd64), Plasma `ksystemstats` 6.8.4, ZFS root, one NVMe drive, one battery.

## Contents

| File | Purpose |
|---|---|
| `ksystemstats-freebsd.patch` | Source changes to the disk, memory and power plugins |
| `overview.page` | Customised Overview page |
| `history.page` | Customised History page |

## What changes

### Plugin fixes

| Area | Before | After |
|---|---|---|
| Disk usage | 0% on ZFS | One entry per ZFS pool (`disk/<pool>/…`), and "All Disks" includes it |
| Used memory | Showed all RAM as used unless "free" was also being watched | Correct on its own (total minus free) |
| Memory detail | Not available | `active`, `inactive`, `laundry`, `wired` (without ZFS cache), `arc` |
| Disk totals | Only speeds | `totalRead` and `totalWrite` per physical disk, since boot |
| Battery | No cycle count | `cycleCount` sensor, read from ACPI every 60 seconds |

### Page changes

**Overview**
- Removed the GPU gauge (no GPU sensors on the source machine).
- Watches "free memory" next to "used".
- Replaced the Applications panel with a process table.

**History**
- Removed the GPU graph.
- Added a **Memory Breakdown** graph with one line per memory type.
- Added **Total Transferred** (network, since boot) beside the speed graph.
- Added **Battery**: charge, charging rate, and details (health, cycles, capacity).
- Added **Disk**: read/write speed, total read/written since boot, and ZFS pool space.

**Both pages** update graphs at most every 1.5 seconds. The process table keeps its own rate.

**Sidebar:** the Applications page is hidden.

---

## Installation

> The commands use `sh` syntax. If your shell is fish, run `sh` first.
> They assume [`doas`](https://man.openbsd.org/doas) is set up; `sudo` works too.

### 1. Check the version

```sh
pkg query %v plasma6-ksystemstats
```

The patch is for **6.8.4** (a suffix such as `_1` is fine). For other versions, see [Other versions](#other-versions).

### 2. Install build tools

```sh
doas pkg install cmake-core ninja kf6-extra-cmake-modules gettext-tools gettext-runtime \
    qt6-base kf6-kcoreaddons kf6-kdbusaddons kf6-ki18n kf6-kio kf6-solid \
    plasma6-libksysguard libudev-devd libglvnd xorgproto
```

### 3. Download, verify and patch

Set `KIT` to the folder that holds this README.

```sh
KIT=$HOME/Projects/Claude/freebsd-system-monitor
mkdir -p ~/build/ksystemstats && cd ~/build/ksystemstats

URL=https://download.kde.org/stable/plasma/6.8.4/ksystemstats-6.8.4.tar.xz
fetch $URL
fetch -o expected.sha256 $URL.sha256
cat expected.sha256; sha256 -q ksystemstats-6.8.4.tar.xz   # the two hashes must match

tar -xf ksystemstats-6.8.4.tar.xz
cd ksystemstats-6.8.4
patch -p1 < "$KIT/ksystemstats-freebsd.patch"
```

### 4. Build the three plugins

```sh
cmake -S . -B build -G Ninja -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_INSTALL_PREFIX=/usr/local -DBUILD_TESTING=OFF
ninja -C build ksystemstats_plugin_disk ksystemstats_plugin_memory ksystemstats_plugin_power
```

### 5. Back up and install

```sh
DIR=/usr/local/lib/qt6/plugins/ksystemstats
mkdir -p ~/build/ksystemstats/backup

for p in disk memory power; do
    f=ksystemstats_plugin_$p.so
    cp -pn $DIR/$f ~/build/ksystemstats/backup/     # -n keeps the first original
    doas install -s -m 0755 build/bin/$f $DIR/$f
done

doas pkg lock plasma6-ksystemstats                  # stops upgrades overwriting the files
pkill -x ksystemstats                               # it restarts on demand
```

### 6. Install the pages

Close System Monitor first.

```sh
PAGES=$HOME/.local/share/plasma-systemmonitor
mkdir -p $PAGES
for p in overview history; do
    [ -f $PAGES/$p.page ] && cp -p $PAGES/$p.page $PAGES/$p.page.orig
    cp "$KIT/$p.page" $PAGES/
done

kwriteconfig6 --file systemmonitorrc --group General --key hiddenPages applications.page
```

### 7. Adjust for your hardware

The History page names the source machine's pool (`zroot`) and NVMe driver (`nda`).

```sh
zpool list -H -o name     # your pool name
sysctl -n kern.disks      # your disk names, e.g. nda0, nvd0 or ada0
```

If they differ, edit the page (replace `mypool`, and `ada` with your driver prefix):

```sh
sed -i '' 's|disk/zroot/|disk/mypool/|g; s|disk/nda|disk/ada|g' \
    ~/.local/share/plasma-systemmonitor/history.page
```

The **Memory Breakdown** graph has a fixed top equal to the source machine's RAM. Set it to yours:

```sh
sed -i '' "s|^rangeToY=.*|rangeToY=$(sysctl -n hw.physmem)|" \
    ~/.local/share/plasma-systemmonitor/history.page
```

On a desktop without a battery, open **History → Edit Page** and remove the Battery section.

---

## Verify

Run inside your Plasma session:

```sh
kstatsviewer disk/all/usedPercent          # not 0
kstatsviewer memory/physical/used          # less than total
kstatsviewer memory/physical/arc           # ZFS cache size
kstatsviewer --list | grep cycleCount      # one line per battery
```

Then open System Monitor and check the Overview and History pages.

Read/write and network speeds need two samples, so a single `kstatsviewer` reading may show 0.

---

## Understanding the numbers

**Memory: System Monitor vs `htop`.** "Used" here is total minus free, so it includes inactive pages and the ZFS cache. `htop` leaves most of those out and shows a much lower figure. The Memory Breakdown graph shows where the difference is.

**Disk percentage vs `df`.** The figure is for the whole pool, as in `zfs list`, including other datasets, snapshots and swap volumes. `df /` covers only one dataset.

**Total Transferred.** Interface counters, reset on reboot. It is not a monthly usage record.

## Not fixed

| Item | Reason | Alternative |
|---|---|---|
| Applications view | Needs Linux cgroups | Processes page (tree view) |
| Per-process Read/Write | The FreeBSD process code does not collect it | `top -m io` |
| GPU readings | No GPU sensors available on the tested hardware | n/a |

## Known limits

- Tested on one machine. These install steps have not been run on a second, clean system.
- Disk read/write covers physical disks that have a partition table, not individual pools.
- With several batteries, cycle counts are matched by detection order.

---

## Upgrades

The locked package stays at its version while the rest of Plasma moves on, which can eventually break it. To upgrade:

```sh
doas pkg unlock plasma6-ksystemstats
doas pkg upgrade
```

This restores the stock plugins. Then repeat steps 3–5 with the new version.

### Other versions

Replace `6.8.4` in step 3 with your version and try the patch with `patch -p1 --dry-run` first. If any part fails, do not install: the changes need porting to that source.

## Uninstall

```sh
for p in disk memory power; do
    f=ksystemstats_plugin_$p.so
    doas install -m 0755 ~/build/ksystemstats/backup/$f /usr/local/lib/qt6/plugins/ksystemstats/$f
done
doas pkg unlock plasma6-ksystemstats
pkill -x ksystemstats

# Close System Monitor, then:
cd ~/.local/share/plasma-systemmonitor
for p in overview history; do
    if [ -f $p.page.orig ]; then mv $p.page.orig $p.page; else rm $p.page; fi
done
kwriteconfig6 --file systemmonitorrc --group General --key hiddenPages --delete
```

## Licence

The patch modifies KDE's [ksystemstats](https://invent.kde.org/plasma/ksystemstats) and follows the licences of the files it changes (GPL-2.0-only OR GPL-3.0-only OR LicenseRef-KDE-Accepted-GPL).
