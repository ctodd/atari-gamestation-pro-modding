# Rootfs Patch — SD Card Hook Injection

## Confirmed injection point (from rootfs analysis)

The init system is **BusyBox init** reading `/etc/inittab`.

`rcS` runs all `/etc/init.d/S??*` scripts in numerical order:

| Script | Purpose |
|---|---|
| S01logging | Syslog |
| S10udev | Device manager |
| S20urandom | Entropy |
| S21mountall.sh | Filesystem mounts |
| S40_recovery | Recovery mode check |
| S40network | `ifup -a` (lo only by default) |
| **S48sdcard_hook ← inject here** | Our SD card hook |
| S49launcher | Plays boot video, starts `/usr/bin/game` |
| S50dropbear | SSH server (already in firmware!) |
| S50usbdevice | USB device setup |
| S99input-event-daemon | Input events |

**S48 is free** — create `/etc/init.d/S48sdcard_hook` (no `.sh` extension so BusyBox forks it rather than sourcing).

## What to inject

Copy `firmware/custom/scripts/mount_sd_hook.sh` to the squashfs-root and name it:

```
squashfs-root/etc/init.d/S48sdcard_hook
```

No inittab modification needed.

## Commands

```bash
# After make firmware-extract-rootfs:
cp firmware/custom/scripts/mount_sd_hook.sh \
   firmware/v1.30/squashfs-root/etc/init.d/S48sdcard_hook
chmod 755 firmware/v1.30/squashfs-root/etc/init.d/S48sdcard_hook

# Rebuild squashfs (auto-detects compression from original):
COMP=$(unsquashfs -s firmware/v1.30/rootfs.img | awk '/^Compression/{print $2}')
mksquashfs firmware/v1.30/squashfs-root \
            firmware/v1.30/rootfs-custom.img \
            -comp ${COMP:-gzip} -noappend

# Splice into the firmware image at LBA 11264:
cp firmware/v1.30/Firmware.img firmware/build/Firmware-custom.img
dd if=firmware/v1.30/rootfs-custom.img \
   of=firmware/build/Firmware-custom.img \
   bs=512 seek=11264 conv=notrunc
```

Or just: `make firmware-build-custom`

## Boot sequence context

```
power on
  → Rockchip MaskROM / U-Boot
  → Linux 4.4.194 kernel
  → BusyBox init reads /etc/inittab
      ::sysinit: /bin/mount ...
      ::sysinit: /etc/init.d/rcS
         → S48sdcard_hook  ← OUR HOOK
              detect SD card, mount if mount_sd.ini present,
              copy /data to SD on first boot,
              bind-mount /sdcard/data → /data,
              run /sdcard/agsp/startup.sh
         → S49launcher
              /usr/bin/ffplay logo.mp4
              /usr/bin/game &   ← MiniGUI frontend reads games.db
      ::respawn: /bin/sh   (also in inittab — ash shell on ttyFIQ0)
      ::shutdown: /etc/init.d/rcK
```

## Key firmware facts (from rootfs analysis)

- **Frontend**: `/usr/bin/game` — MiniGUI 3.2 based, uses DRM/KMS (`libdrm.so.2`), linked against `libminigui_ths-3.2.so.0`. No libmali in static deps.
- **Games database**: `/usr/local/share/minigui/res/db/games.db` — table `tbl_game` (see gen_games_ini.sh for full schema)
- **ROM path**: `{timer}/{game}{suffix}` from tbl_game columns
- **SSH**: dropbear already included, starts at boot — just needs network
- **Network**: `/etc/network/interfaces` only has loopback by default; `S40network` runs `ifup -a`
- **libmali**: `libmali-utgard-400-r7p0-wayland.so` (Mali 400, Wayland build) — symlinked as `libmali.so` and `libmali.so.1`
- **Display**: DRM/KMS via `card0-HDMI-A-1`, not pure framebuffer
