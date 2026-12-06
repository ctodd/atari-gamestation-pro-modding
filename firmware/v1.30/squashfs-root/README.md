# firmware/v1.30/squashfs-root — Extracted Root Filesystem

This directory is the unpacked **root filesystem** from `Firmware.img`
partition 4 (squashfs, LBA 11264).

**Not tracked in git** — large binary/licensed content; reproduced on demand.

## How to reproduce

```sh
make firmware-extract-rootfs
```

This unsquashes the squashfs image from `Firmware.img` into this directory.

## Key files and locations

| Path | Description |
|------|-------------|
| `etc/inittab` | Init configuration — defines the boot sequence |
| `etc/init.d/S49launcher` | Launcher startup script |
| `usr/bin/game` | Main game launcher binary |
| `usr/local/share/minigui/res/db/games.db` | SQLite game metadata database |
| `usr/lib/libretro/` | Bundled libretro cores (.so files) |
| `usr/local/lib/libretro/` | Additional libretro cores |
| `lib/modules/` | Kernel modules shipped with firmware |
