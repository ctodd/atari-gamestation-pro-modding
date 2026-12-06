# Rootfs patch: injecting mount_sd_hook.sh into the init system

This document explains how `mount_sd_hook.sh` is added to the official 1.30
firmware so it runs at every boot before `/usr/bin/game`.

The exact injection point is **not yet known** — it must be determined by
extracting and inspecting the squashfs root partition. This README documents
what to look for and how to apply the patch once the structure is confirmed.

---

## Step 0: extract the rootfs

```sh
make firmware-extract-rootfs
```

This runs `dd` to slice the rootfs partition from `Firmware.img`, then
`unsquashfs` to expand it into `firmware/v1.30/squashfs-root/`.

---

## Step 1: locate the init system

Inspect the extracted tree for the init entry point. Work through these in
order — the first match wins.

### 1a. `/etc/inittab` (most likely — BusyBox init)

```sh
cat firmware/v1.30/squashfs-root/etc/inittab
```

BusyBox init reads `/etc/inittab` and runs `sysinit` entries before the login
gettys. A typical RK3032 vendor init looks like:

```
::sysinit:/etc/init.d/rcS
::respawn:/sbin/getty -L ttyS0 115200 vt100
::restart:/sbin/init
::ctrlaltdel:/sbin/reboot
```

The game launcher is probably also started from `inittab` or from `rcS`.

### 1b. `/etc/init.d/rcS`

```sh
cat firmware/v1.30/squashfs-root/etc/init.d/rcS
```

`rcS` is sourced by BusyBox init as the main startup script. It typically
mounts filesystems, sets up networking, and launches the application.

### 1c. `/etc/rc.local`

```sh
cat firmware/v1.30/squashfs-root/etc/rc.local
```

Some vendor builds call `rc.local` from `rcS` as a late hook.

### 1d. Whatever starts `/usr/bin/game`

```sh
grep -r 'usr/bin/game' firmware/v1.30/squashfs-root/etc/
grep -r 'usr/bin/game' firmware/v1.30/squashfs-root/
```

The game launcher binary at `/usr/bin/game` is what runs the AGSP frontend.
Our hook must run **before** this line so that `/data` is already remounted
from the SD card when the frontend starts reading `games.db`.

---

## Step 2: copy the hook script into the rootfs

Place the hook at a stable path that is easy to reference from `inittab` or
`rcS`. We use `/etc/init.d/sdcard_hook.sh`:

```sh
cp firmware/custom/scripts/mount_sd_hook.sh \
   firmware/v1.30/squashfs-root/etc/init.d/sdcard_hook.sh

chmod +x firmware/v1.30/squashfs-root/etc/init.d/sdcard_hook.sh
```

Also copy the system-side startup.sh and the helper scripts to `/data/`.
They must already be in `/data` before the SD card is mounted, because
`mount_sd_hook.sh` sources `/sdcard/agsp/startup.sh` which in turn calls
them via `/data/gen_games_ini.sh` and `/data/import_games_ini.sh`.

```sh
cp firmware/custom/scripts/startup.sh \
   firmware/v1.30/squashfs-root/data/startup.sh

cp firmware/custom/scripts/gen_games_ini.sh \
   firmware/v1.30/squashfs-root/data/gen_games_ini.sh

cp firmware/custom/scripts/import_games_ini.sh \
   firmware/v1.30/squashfs-root/data/import_games_ini.sh

chmod +x firmware/v1.30/squashfs-root/data/startup.sh \
         firmware/v1.30/squashfs-root/data/gen_games_ini.sh \
         firmware/v1.30/squashfs-root/data/import_games_ini.sh
```

---

## Step 3: apply the inittab patch

The hook must be called **before** the line that starts `/usr/bin/game`.

### Case A: direct inittab entry (preferred)

Add a `sysinit` line immediately before the game launcher line.

**Before:**
```
::sysinit:/etc/init.d/rcS
::once:/usr/bin/game
```

**After:**
```
::sysinit:/etc/init.d/rcS
::sysinit:/etc/init.d/sdcard_hook.sh
::once:/usr/bin/game
```

The `::sysinit:` prefix runs the script once at boot, in order. If the game
launcher uses `::respawn:` instead of `::once:`, the hook entry must still be
`::sysinit:` so it runs exactly once.

### Case B: call from rcS

If the game launcher is started from `rcS` rather than directly from
`inittab`, add the hook call inside `rcS` before the line that starts the game:

**Before:**
```sh
# ... mount setup, etc.
/usr/bin/game &
```

**After:**
```sh
# ... mount setup, etc.
/etc/init.d/sdcard_hook.sh
/usr/bin/game &
```

### Case C: call from rc.local

Same pattern — insert the call before the game launcher invocation.

---

## Step 4: rebuild the squashfs partition

```sh
# Record the original squashfs parameters first:
#   unsquashfs -s firmware/v1.30/rootfs.img
# This shows: Compression (lzo/xz/gzip), Block size, Flags.
# Use the same settings when rebuilding.

mksquashfs firmware/v1.30/squashfs-root \
            firmware/v1.30/rootfs-custom.img \
            -noappend \
            -comp lzo \          # TODO: replace with actual compression from -s output
            -b 131072             # TODO: replace with actual block size from -s output
```

> **Important:** the rebuilt image must be ≤ the original rootfs partition
> size (74 MB, 151552 × 512 B sectors). Check with `du -sh rootfs-custom.img`.

---

## Step 5: flash the modified rootfs partition only

Do **not** reflash the loader, U-Boot, or boot partitions. Only the rootfs
needs to change.

```sh
# Enter MaskROM: hold the rear button while connecting USB-C.
rkdeveloptool ld                              # confirm device
rkdeveloptool ppt                             # read partition table
rkdeveloptool wl 11264 firmware/v1.30/rootfs-custom.img
```

`11264` is the rootfs start LBA from `docs/firmware-findings.md`. Confirm it
matches your `rkdeveloptool ppt` output before writing.

---

## Recovery

If the modified firmware does not boot:

1. Enter MaskROM (hold rear button at power-on).
2. Write the unmodified partition back:
   ```sh
   rkdeveloptool wl 11264 firmware/v1.30/rootfs.img
   ```
3. Or write the full official image:
   ```sh
   rkdeveloptool wl 0 firmware/v1.30/Firmware.img
   ```

---

## TODO checklist

- [ ] Run `make firmware-extract-rootfs`
- [ ] Read `/etc/inittab` and determine injection point (Case A/B/C above)
- [ ] Record `unsquashfs -s rootfs.img` compression and block size
- [ ] Update `gen_games_ini.sh` and `import_games_ini.sh` with real column names
      after running `sqlite3 squashfs-root/data/games.db .schema`
- [ ] Add a `firmware-build-custom` Makefile target that automates steps 2–4
- [ ] Test the hook with a FAT32 card first (no data risk), then exFAT
