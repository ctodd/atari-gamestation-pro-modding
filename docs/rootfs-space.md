# Rootfs Space Management

The AGSP's rootfs squashfs partition is exactly **74 MB** (77,594,624 bytes = 151,552 × 512 B sectors). The stock 1.30 firmware fills it to the byte. Any addition to the squashfs risks overflowing into the adjacent data partition.

---

## Firmware size safety

`make firmware-build-custom` checks the new squashfs size before writing:
- Limit: **77,491,200 bytes** (74 MB minus 100 KB buffer)
- If exceeded: build fails with a clear message; `Firmware-custom.img` is not modified

---

## Files safe to remove

Identified by [4096kb.gay's DOOM port](https://4096kb.gay/posts/myarcadedoom), confirmed present in firmware 1.30:

| Path in squashfs-root | Uncompressed | Description | Safe to remove? |
|---|---|---|---|
| `usr/local/share/minigui/res/images/Scrolling.gif` | **6.7 MB** | Scrolling box art animation — used in original firmware, unused in 1.30 UI | ✓ Yes |
| `etc/gbqq1.wav` | **9.1 MB** | Unidentified foreign music — no reference in any init script | ✓ Yes |
| `usr/local/share/minigui/res/images/legal.jpg` | **0.8 MB** | Arcade1Up legal image — not shown in 1.30 UI | ✓ Yes |
| `usr/local/share/minigui/res/images/logo.jpg` | **0.1 MB** | Arcade1Up logo — not shown in 1.30 UI | ✓ Yes |
| `usr/lib/libretro/snes9x2002_libretro.so` | **0.4 MB** | Redundant SNES core — `snes9x_libretro.so` handles game_type 3; this core has no game_type assignment | ✓ Yes |
| `usr/lib/libretro/stella_libretro.so` | **1.7 MB** | Unused Stella core — game_type 15 (paddle games) calls `/usr/bin/stella` binary directly, not this core | ✓ Yes |
| `usr/local/share/minigui/res/images/logo.mp4` | **1.8 MB** | Boot logo video played by `ffplay` in S49launcher | ⚠️ Optional |

**Total savings (without logo.mp4):** ~18.8 MB uncompressed → ~8–9 MB compressed headroom  
**Total savings (with logo.mp4):** ~20.6 MB uncompressed → ~9–10 MB compressed headroom

If `logo.mp4` is removed, also comment out or remove the `ffplay` line in `S49launcher`:
```sh
# in squashfs-root/etc/init.d/S49launcher, comment this line:
# /usr/bin/ffplay -x 1280 -y 720 -hide_banner -nostats -fs -vcodec h264 -autoexit \
#     /usr/local/share/minigui/res/images/logo.mp4 && dd if=/dev/zero of=/dev/fb0
```

---

## How much space a typical addition needs

| Addition | Uncompressed | Notes |
|---|---|---|
| `S48sdcard_hook` (our init script) | ~2 KB | Effectively zero impact on compressed squashfs |
| A new libretro core (e.g., `prboom_libretro.so`) | 1–4 MB | Depends on the core |
| DOOM WAD file (`doom1.wad`) | 4.2 MB | Should go on SD card, not in squashfs |
| `fbterm` / `yaft` framebuffer terminal | 0.2–0.4 MB | Can also live on SD card instead |
| OpenSSH server (alternative to dropbear) | 1–2 MB | Dropbear is already in firmware |

**Key principle:** add only what must be in the rootfs (init scripts, essential libs). Everything else belongs on the SD card, which has no size limit.

---

## Space recovery procedure

```bash
# After make firmware-extract-rootfs:
make shell

ROOT=/workspace/firmware/v1.30/squashfs-root

# Remove provably unused files
rm "$ROOT/usr/local/share/minigui/res/images/Scrolling.gif"
rm "$ROOT/etc/gbqq1.wav"
rm "$ROOT/usr/local/share/minigui/res/images/legal.jpg"
rm "$ROOT/usr/local/share/minigui/res/images/logo.jpg"
rm "$ROOT/usr/lib/libretro/snes9x2002_libretro.so"
rm "$ROOT/usr/lib/libretro/stella_libretro.so"

# Optional: also remove boot video and patch the launcher
rm "$ROOT/usr/local/share/minigui/res/images/logo.mp4"
# Edit $ROOT/etc/init.d/S49launcher to comment out the ffplay line

# Rebuild and check size
make firmware-build-custom
# Output will show: "Size check OK — X / 77491200 bytes (Y KB headroom)"
```

You can also add a `firmware-slim-rootfs` target to the Makefile if you want to automate this.

---

## Why SD card is better than rootfs for most additions

- SD card files are not in the squashfs — no size limit beyond the card capacity
- SD card changes don't require reflashing — iterate without entering MaskROM mode
- SD card files persist across firmware updates if you use the same layout
- The init hook (`S48sdcard_hook`) copies `/data` to the card on first boot and bind-mounts it, so game additions go on the card too

The rootfs should only receive the minimum needed to bootstrap the SD card hook. Everything else goes on the SD card via `startup.sh`.
