# Atari Gamestation Pro — Game Development

A development workspace for building custom games, tools, and firmware for the **Atari Gamestation Pro (AGSP)** — a Rockchip RK3032 ARM Linux game console running a vendor-modified RetroArch.

## Quick start

```bash
# 1. Install macOS host tools (rkdeveloptool, Stella, RetroArch, unrar, Rust)
bash scripts/setup-local.sh                        # ~5 min

# 2. Build the dev container
make build && make test                            # ~10 min; confirms 25/25 tools

# 3. Dev shell (cross-compiler, dasm, batariBasic, 7800basic, cc65, Rust/Zig)
make shell

# 4. Visual shell with VNC — run emulators, test games, see output
make build-display && make display                 # then: http://localhost:6080/vnc.html
```

> **Licensed firmware not included.** Download from My Arcade → `firmware/v1.30/README.md`.  
> **New here?** Start with `DEVELOPER.md` — it walks through every step end-to-end.

---

## Hardware

| Component | Detail |
|---|---|
| SoC | Rockchip RK3032 — 2× Cortex-A7 @ 1.0 GHz, Mali-400 MP1 (ARMv7, NEON) |
| RAM | 256 MB DDR3 |
| Storage | ~256 MB SPI NAND (Winbond 25N02KV) |
| OS | Linux 4.4.194, squashfs root, BusyBox ash, SDL2 2.0.7 |
| Ports | Rear: USB-C power + HDMI. Front: 2× USB-C. Side: microSD to 128 GB |
| Debug | 3-pin UART, 115200 baud (disabled in device tree; enable from U-Boot on custom fw) |
| Recovery | Hold rear button at power-on → Rockchip MaskROM; reflash via USB-C |

---

## Project structure

```
atari-game-station-pro/
├── Dockerfile              # dev container (cross-compiler, all build tools)
├── Dockerfile.display      # extends dev + Xvfb/noVNC/Stella/RetroArch
├── docker-compose.yml
├── Makefile
├── docs/
│   ├── modding-guide.md         complete AGSP modding reference
│   ├── hardware-and-roadmap.md  hardware deep-dive and dev roadmap
│   ├── firmware-findings.md     firmware analysis sessions
│   ├── firmware-custom-build.md how to build our custom firmware hook
│   ├── container-guide.md       dev + display container guide
│   ├── windows-vs-macos.md      what requires Windows (and workarounds)
│   └── bookmarks.html           research bookmarks
├── firmware/
│   ├── v1.30/
│   │   ├── README.md           ← download instructions (see this file)
│   │   ├── Firmware.img        ← NOT in git (225 MB, licensed)
│   │   ├── Loader.bin          ← NOT in git (licensed)
│   │   └── data/               ← NOT in git (licensed game ROMs)
│   ├── custom/
│   │   ├── README.md           clean-room recreation of Brad's approach
│   │   ├── scripts/            our hook scripts (committed)
│   │   ├── patches/            rootfs injection docs
│   │   └── sdcard/             SD card template files
│   └── build/                  build artifacts (gitignored)
├── pcuae/
│   └── README.md               ← download instructions (see this file)
├── scripts/
│   ├── setup-local.sh          macOS host tool installer
│   ├── start-display.sh        display container entrypoint
│   └── docker-test.sh          container tool verification
├── src/                        custom game and tool source code
└── tools/
    ├── ext2_reader.py          pure-Python ext2 reader (our tool)
    └── README.md               ← download instructions for AGSPGameManager
```

---

## Dev containers

| Container | Use for | Display? | ARMv7 binaries? |
|---|---|---|---|
| `agsp-dev` | cross-compile, build ROMs, firmware analysis | no | yes (native on arm64 kernel) |
| `agsp-dev-display` | test games visually, run Stella/RetroArch, check SDL2 output | noVNC on :6080 | yes |

**Key fact:** Docker Desktop on Apple Silicon runs a native arm64 Linux kernel that supports AArch32 compat mode. Cross-compiled ARMv7 binaries run directly in the container — no QEMU needed.

See `docs/container-guide.md` for details.

---

## Firmware

### Emulator stack (stock)

| game_type | System | Core |
|---|---|---|
| 1 | NES | fceumm |
| 2 | Genesis | genesis_plus_gx |
| 3 | SNES | snes9x |
| 4 | GB/GBC/GBA | mgba |
| 5 | Atari 2600 | stella2014 |
| 6 | Atari 7800 | prosystem |
| 9/10/11 | Arcade | "Jungle" MAME 2014/2003/2016 (2003 works reliably) |
| 12 | Atari 5200 | atari800 (Altirra BIOS) |
| 13 | Jaguar | virtualjaguar |
| 15 | Atari 2600 paddle | standalone Stella |
| 16 | PC Engine/TG-16 | mednafen |

### Firmware versions

| Version | Source | Notes |
|---|---|---|
| 1.20 | My Arcade (factory) | Minimal SD support |
| 1.30 | My Arcade, 2024 | SD subfolders, .pce, paddle support |
| 1.30c | Brad_from_the_80s, Feb 2024 | Adds startup.sh SD hook; forum-only binary |
| Firmware_modified.img | Mr_T, June 2025 | 1.30c + menu mods + core updates |

### Our custom firmware

We recreate Brad's approach from documentation (`firmware/custom/`). No forum account needed.

```bash
make firmware-extract-rootfs    # unpack official 1.30 rootfs
make firmware-analyze-init      # find init injection point
make firmware-build-custom      # inject hook, repack → firmware/build/Firmware-custom.img
make firmware-flash-custom      # flash via rkdeveloptool (device in MaskROM mode)
```

See `docs/firmware-custom-build.md` for the full walkthrough.

### Flashing on Linux/macOS

```bash
# Enter MaskROM: hold rear button while connecting USB-C
rkdeveloptool ld                                       # confirm device found
rkdeveloptool ppt                                      # read partition table
rkdeveloptool rl 0 <total_sectors> flash-backup.bin   # BACKUP FIRST
rkdeveloptool wl 0 firmware/v1.30/Firmware.img        # write firmware
```

---

## Game development

A spare `game_type` ID in `start_local_sd.sh` can launch any ARMv7 Linux binary or libretro core.

| Approach | Toolchain | Output |
|---|---|---|
| Retro ROM (2600) | batari Basic + dasm (Docker) | .a26 — runs in Stella, stella2014 core |
| Retro ROM (7800) | 7800basic + dasm (Docker) | .a78 — runs in prosystem core |
| 5200 / Atari 8-bit | cc65 (Docker) | .a52 — runs in atari800 core |
| Libretro core (recommended) | C/Rust in Docker → cross-compile armhf | .so — RetroArch handles video/audio/input |
| Native binary | C/Rust/SDL2 in Docker → cross-compile armhf | ELF — full control, handle everything |

### Key constraints

- **glibc:** Firmware built with Linaro GCC 6.3.1 / glibc ~2.23. Pin with `cargo zigbuild --target armv7-unknown-linux-gnueabihf.2.24`
- **Graphics:** Mali-400 GLES2 driver unconfirmed. Plan on software-rendered 2D via `/dev/fb0`
- **Memory:** Budget < 200 MB (frontend may stay resident)
- **Network:** No working setup confirmed yet — kernel driver is the missing piece (see `docs/modding-guide.md`)

### Makefile targets

```bash
make rom-2600 SRC=src/mygame/game.bas   # batari Basic → .a26
make rom-7800 SRC=src/mygame/game.bas   # 7800basic → .a78
make cross-c SRC=src/main.c OUT=main.elf # C → ARMv7 ELF
make cross-rust                          # Rust src/ → ARMv7 (glibc 2.24)
make test-armv7 SRC=./firmware/build/mygame.elf  # run ARMv7 binary in container
```

---

## macOS vs Windows

**Everything in our workflow runs on macOS.** Windows is only needed for three optional third-party tools:

| Tool | Purpose | macOS workaround |
|---|---|---|
| GSP Games Manager (.exe) | Edit games.db via GUI | `sqlite3` CLI directly |
| PCUAE installer (.exe) | Install PCUAE to SD/USB | `7z x` extraction + manual copy |
| AGSP Scraper (Windows binary) | Fetch and resize box art | Build from source: `cargo tauri build` |

See `docs/windows-vs-macos.md` for details and SQL examples.

---

## Recommended first steps

- [ ] Run `bash scripts/setup-local.sh` (native arm64 Homebrew, rkdeveloptool, Stella, RetroArch)
- [ ] `make build && make test` — verify dev container tools
- [ ] `make build-display && make display` — verify noVNC at http://localhost:6080/vnc.html
- [ ] Download official 1.30 firmware → `firmware/v1.30/` (see `firmware/v1.30/README.md`)
- [ ] `make firmware-info` — read partition table from Firmware.img
- [ ] `make firmware-extract-rootfs` — unsquashfs the rootfs
- [ ] `make firmware-analyze-init` — find the init injection point
- [ ] Back up flash: `rkdeveloptool rl 0 <sectors> flash-backup.bin`
- [ ] Solder UART header — enables U-Boot access and kernel log
- [ ] Build a 2600 game: `make rom-2600 SRC=src/hello-2600/game.bas`

---

## Sources

- [AtariAge: Custom firmware thread](https://forums.atariage.com/topic/361263-custom-firmware-for-atari-gamestation-pro/)
- [My Arcade firmware 1.30](https://myarcade.com/pages/atari-gamestation-firmware-upgrade-to-v-1-3-only)
- [TCRF: Atari Gamestation Pro](https://tcrf.net/Atari_Gamestation_Pro)
- [4096kb teardown](https://4096kb.gay/posts/myarcadedoom)
- [PCUAE AGSP Edition](https://projectcarouselusb.eu/pcuae-agsp-edition/)
- [AGSP Scraper source](https://github.com/devintyler/ags-scraper)
- [Atari Dev Studio](https://github.com/chunkypixel/atari-dev-studio)
- [Rockchip rkdeveloptool](https://opensource.rock-chips.com/wiki_Rkdeveloptool)
