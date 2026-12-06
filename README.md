# Atari Gamestation Pro — Game Development

A development workspace for building custom games, tools, and firmware for the **Atari Gamestation Pro (AGSP)** — a Rockchip RK3032 ARM Linux game console. By Chris Miller.

## Quick start

```bash
# One-command setup (macOS host tools + both containers + firmware check)
bash scripts/setup.sh          # ~20 min total; safe to re-run

# Then start the display container to test games via VNC
bash scripts/display-start.sh  # → http://localhost:6080/vnc.html  or  TigerVNC :5900
```

> **Licensed firmware not included.** See `firmware/v1.30/README.md` for the download link.  
> **Full walkthrough:** `DEVELOPER.md` — setup through first flash, end to end.

---

## Hardware

| Component | Detail |
|---|---|
| SoC | Rockchip RK3032 — 2× Cortex-A7 @ 1.0 GHz, Mali-400 MP1 (ARMv7, NEON) |
| RAM | 256 MB DDR3 |
| Storage | ~256 MB SPI NAND (Winbond 25N02KV) |
| OS | Linux 4.4.194, squashfs root (read-only), BusyBox ash, SDL2 2.0.7 |
| Frontend | `/usr/bin/game` — MiniGUI 3.2, renders via DRM/KMS (`libdrm.so.2`) |
| Ports | Rear: USB-C power + HDMI. Front: 2× USB-C. Side: microSD to 128 GB |
| Debug | 3-pin UART, 115200 baud (disabled in device tree; enable from U-Boot on custom fw) |
| Recovery | Hold rear button at power-on → Rockchip MaskROM; reflash via USB-C |

---

## Project structure

```
atari-game-station-pro/
├── AGENTS.md               AI agent context (read by Kiro + other harnesses)
├── CONTRIBUTING.md
├── DEVELOPER.md            end-to-end developer setup walkthrough
├── LICENSE                 MIT
├── Makefile                all workflow commands — `make help`
├── Dockerfile              dev container (cross-compiler, all build tools)
├── Dockerfile.display      extends dev + Xvfb/noVNC/Stella/RetroArch
├── docker-compose.yml
├── cores/
│   ├── arm64/              arm64 libretro cores for the display container
│   └── arm32-device/       ARM32 cores for the physical AGSP (18 cores, deploy to SD)
├── docs/
│   ├── display-cheatsheet.md   VNC usage, controller mappings, troubleshooting
│   ├── firmware-custom-build.md  custom firmware workflow
│   ├── firmware-findings.md    rootfs analysis sessions
│   ├── hardware-and-roadmap.md hardware deep-dive with 71 citations
│   ├── modding-guide.md        practical modding reference
│   ├── references.md           consolidated URL list
│   ├── rootfs-space.md         removable files, space recovery
│   ├── security.md             container security model
│   ├── usb-and-networking.md   USB ports, kernel modules, networking
│   └── windows-vs-macos.md     what requires Windows (and workarounds)
├── firmware/
│   ├── v1.30/
│   │   ├── README.md           ← download instructions
│   │   ├── Firmware.img        ← NOT in git (225 MB, licensed)
│   │   ├── data/               ← NOT in git (licensed game ROMs, 815 files)
│   │   └── squashfs-root/      ← NOT in git (extracted rootfs — `make firmware-extract-rootfs`)
│   ├── custom/
│   │   ├── scripts/            SD card hook scripts (mount, startup, games.ini gen)
│   │   ├── patches/            confirmed init injection point: /etc/init.d/S48sdcard_hook
│   │   └── sdcard/             SD card template files
│   ├── build/                  firmware build outputs (gitignored)
│   └── kernel-src/             ← NOT in git; clone Rockchip 4.4 BSP here for USB modules
├── pcuae/
│   └── README.md               ← download + extraction instructions (needs unrar, not 7z)
├── scripts/
│   ├── README.md               script index — use `make help` instead of calling these directly
│   ├── setup.sh                one-time developer setup (host tools + containers + checks)
│   ├── display-start.sh        stop → start display container, print VNC password
│   ├── display-stop.sh         stop display container
│   ├── display-rebuild.sh      no-cache rebuild + start (use after Dockerfile changes)
│   ├── display-shell.sh        second terminal in running display container
│   └── dev-shell.sh            headless dev container shell
├── src/
│   ├── hero-smash/             reference libretro core (C, 1280×720 RGB565, two-player)
│   └── terminal/               yaft framebuffer terminal (ARMv7, for the physical device)
└── tools/
    ├── ext2_reader.py          pure-Python ext2 reader
    └── README.md               ← AGSPGameManager download instructions
```

---

## Containers

| Container | Image | Use for |
|---|---|---|
| Dev | `agsp-dev` | Cross-compile, firmware analysis, ROM building — headless |
| Display | `agsp-dev-display` | Test games visually — Xvfb + noVNC + Stella + RetroArch |

**ARM32 on arm64:** Docker Desktop on Apple Silicon runs a native arm64 Linux kernel that supports AArch32 compat mode. Cross-compiled ARMv7 binaries run directly — no QEMU.

### Display container

```bash
bash scripts/display-start.sh   # start (builds image if needed)
bash scripts/display-stop.sh    # stop
bash scripts/display-rebuild.sh # no-cache rebuild + start (after Dockerfile.display changes)
bash scripts/display-shell.sh   # second terminal in a running container
make cores-populate              # copy arm64 cores from image to cores/arm64/
```

Connect:
- Browser (no password): http://localhost:6080/vnc.html
- TigerVNC (`make install-vnc`): `localhost:5900` — password shown in startup banner

In VNC: `stella`, `retroarch`, `agsp-launch` (auto-picks core by extension). **Do not use RetroArch's Scan Directory** — it segfaults in this version. Launch games directly with `agsp-launch` or `retroarch -L core.so rom`.

See `docs/display-cheatsheet.md` for controller mappings, clipboard, and troubleshooting.

---

## Firmware

### Confirmed init sequence (from rootfs analysis)

```
BusyBox init → /etc/inittab → rcS runs all S??* →
  S48sdcard_hook  ← our injection point (slot confirmed free)
  S49launcher     ← /usr/bin/ffplay logo.mp4 && /usr/bin/game
  S50dropbear     ← SSH server already in firmware (needs network module)
```

### Emulator stack

| game_type | System | Core |
|---|---|---|
| 1 | NES | fceumm |
| 2 | Genesis | genesis_plus_gx |
| 3 | SNES | snes9x |
| 4 | GB/GBC/GBA | mgba |
| 5 | Atari 2600 | stella2014 |
| 6 | Atari 7800 | prosystem |
| 9/10/11 | Arcade | Jungle2014/2003/2016 (MAME forks; 2003 works reliably) |
| 12 | Atari 5200 | a5200 |
| 14 | Jaguar | virtualjaguar |
| 15 | Atari 2600 paddle | standalone Stella (`/usr/bin/stella`) |
| 16 | PC Engine/TG-16 | mednafen_pce_fast |
| 17 | Commodore PET | vice_xpet |

### Games database (confirmed schema)

`/usr/local/share/minigui/res/db/games.db` — table `tbl_game`:  
ROM path = `{timer}/{game}{suffix}` (e.g. `/data/Games/Atari_Games/Atari 2600/Adventure.a26`)

### Custom firmware

Inspired by Brad_from_the_80s's 1.30c work, implemented independently from documentation. The init hook (`S48sdcard_hook`) mounts an exFAT SD card, copies `/data` on first boot, and runs `/sdcard/agsp/startup.sh`.

```bash
make firmware-extract-rootfs    # dd + unsquashfs → firmware/v1.30/squashfs-root/
make firmware-analyze-init      # confirm S48 injection point
make firmware-build-custom      # inject hook, repack, size-check → firmware/build/Firmware-custom.img
make firmware-flash-custom      # rkdeveloptool (device in MaskROM mode)
```

See `docs/firmware-custom-build.md`.

### Flashing

```bash
# MaskROM: hold rear button, then plug USB-C into Mac
rkdeveloptool ld                                       # confirm device found
rkdeveloptool rl 0 <total_sectors> flash-backup.bin   # BACKUP FIRST
rkdeveloptool wl 0 firmware/v1.30/Firmware.img        # write firmware
```

### Rootfs space

The rootfs partition is exactly full (74 MB). `make firmware-build-custom` enforces a size check. Up to ~9 MB can be recovered by removing unused files — see `docs/rootfs-space.md`.

---

## Game development

Libretro cores are the recommended approach: write a C `.so` that implements `retro_run()` / `video_cb()` / `input_cb()`. RetroArch handles the DRM/KMS display pipeline — your core provides pixel data at 1280×720 RGB565 and RetroArch puts it on screen.

**Reference implementation:** `src/hero-smash/` — a complete two-player libretro core with software rendering, drunk-movement mechanics, and games.ini integration notes.

| Approach | Toolchain | Output |
|---|---|---|
| Libretro core (recommended) | C in dev container → `arm-linux-gnueabihf-gcc -shared` | `.so` via `start_local_sd.sh` |
| Atari 2600 ROM | batari Basic + dasm | `.a26` — stella2014 core |
| Atari 7800 ROM | 7800basic + dasm | `.a78` — prosystem core |
| Atari 5200 / 8-bit | cc65 | `.a52` — a5200 core |
| Native SDL2 binary | C/Rust → cross-compile armhf | ELF — full control |

### Constraints

- **Display:** 1280×720 max via DRM/KMS. RetroArch renders for you if using the libretro API.
- **glibc:** firmware built with Linaro GCC 6.3.1 / glibc ~2.23. For Rust: `cargo zigbuild --target armv7-unknown-linux-gnueabihf.2.24`
- **Memory:** budget well under 200 MB (frontend stays resident)
- **Audio:** SDL2 2.0.7 with ALSA. Mute in the display container (`SDL_AUDIODRIVER=dummy`).
- **Network:** USB Ethernet needs `r8152.ko` or similar built for Linux 4.4.194. See `docs/usb-and-networking.md`.

### Makefile targets

```bash
make shell                                    # dev container
make cross-c SRC=src/game.c OUT=game.elf     # C → ARMv7 ELF
make cross-rust                               # Rust src/ → ARMv7 (glibc 2.24)
make rom-2600 SRC=src/game.bas               # batari Basic → .a26
make rom-7800 SRC=src/game.bas               # 7800basic → .a78
make test-armv7 SRC=./game.elf               # run ARMv7 binary in container (no QEMU)
```

---

## macOS vs Windows

Everything in this workflow runs on macOS. Windows is only needed for three optional tools:

| Tool | macOS workaround |
|---|---|
| GSP Games Manager (.exe) | `sqlite3` CLI directly |
| PCUAE installer (.exe) | `unrar x -y pcuae/*.exe dest/` (needs `unrar` from RARLAB, not p7zip — it's RAR5) |
| AGSP Scraper (Windows binary) | `cargo tauri build` from source |

See `docs/windows-vs-macos.md`.

---

## First steps

```bash
bash scripts/setup.sh                   # one-time: host tools + containers + checks
bash scripts/display-start.sh          # start VNC display (password shown at startup)
# Download firmware → firmware/v1.30/Firmware.img (see firmware/v1.30/README.md)
make firmware-info                      # read partition table
make firmware-extract-rootfs            # unpack rootfs
# Back up device flash before anything else:
# rkdeveloptool rl 0 <sectors> firmware/build/original-backup.bin
```

---

## Sources

- [AtariAge: Custom firmware thread](https://forums.atariage.com/topic/361263-custom-firmware-for-atari-gamestation-pro/)
- [My Arcade firmware 1.30](https://myarcade.com/pages/atari-gamestation-firmware-upgrade-to-v-1-3-only)
- [4096kb.gay: DOOM port / teardown](https://4096kb.gay/posts/myarcadedoom)
- [TCRF analysis](https://tcrf.net/Atari_Gamestation_Pro)
- [PCUAE AGSP Edition](https://projectcarouselusb.eu/pcuae-agsp-edition/)
- [Atari Dev Studio](https://github.com/chunkypixel/atari-dev-studio)
- [libretro core development](https://docs.libretro.com/development/cores/developing-cores/)
- Full reference list: `docs/references.md`
