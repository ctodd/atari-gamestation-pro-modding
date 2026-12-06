# Cores

RetroArch libretro core binaries. The `.so` files are gitignored — only
the directory structure and READMEs are tracked. Cores are reproduced by
running `make display` (which copies system cores) or by extracting from
PCUAE / downloading from the libretro buildbot.

## arm64/ — display container (testing on your Mac)

arm64 libretro `.so` files for the display container's RetroArch (arm64 Linux).
These are what you use to test games visually via VNC.

Reproduced by running inside the container:
```bash
cp /usr/lib/aarch64-linux-gnu/libretro/*.so /workspace/cores/arm64/
```
Or download more from: https://buildbot.libretro.com/nightly/linux/aarch64/latest/

## arm32-device/ — AGSP device (deploying to SD card)

ARM32 hard-float libretro `.so` files for the actual AGSP hardware.
Sourced from the device firmware and PCUAE.

To deploy to the AGSP:
1. Create `/sdcard/cores/` on the SD card
2. Copy desired `.so` files from this directory there
3. In `start_local_sd.sh`, route new `game_type` IDs to `/sdcard/cores/yourcore_libretro.so`

**Important:** these are arm32 binaries — they run on the AGSP device and in the
display container (arm64 kernel supports AArch32), but NOT in arm64 RetroArch.
Use the arm64 versions for display-container testing.

| Core | System | game_type (device) |
|---|---|---|
| stella2014_libretro.so | Atari 2600 | 5 |
| stella_libretro.so | Atari 2600 (paddle) | — (unused, game_type 15 uses /usr/bin/stella) |
| prosystem_libretro.so | Atari 7800 | 6 |
| a5200_libretro.so | Atari 5200 | 12 |
| a5200_libretro_new.so | Atari 5200 (new) | 13 |
| fceumm_libretro.so | NES | 1 |
| genesisplusgx_libretro.so | Sega Genesis | 2 |
| snes9x_libretro.so | SNES | 3 |
| snes9x2002_libretro.so | SNES (unused) | — |
| mgba_libretro.so | GB/GBC/GBA | 4 |
| mednafen_pce_fast_libretro.so | PC Engine | 16 |
| vice_xpet_libretro.so | Commodore PET | 17 |
| Jungle2003_libretro.so | Arcade (MAME 2003) | 10 |
| Jungle2014_libretro.so | Arcade (MAME 2014) | 9 |
| Jungle2016_libretro.so | Arcade (MAME 2016) | 11 |
| mame2003_libretro.so | Arcade (MAME 2003, PCUAE) | custom game_type |
| mame2014_libretro.so | Arcade (MAME 2014, PCUAE) | custom game_type |
| mame2016_libretro.so | Arcade (MAME 2016, PCUAE) | custom game_type |
