# AGSP Modding Project — Agent Steering

This file provides persistent context for AI agents working on the Atari Gamestation Pro modding and game development project.

## Project identity

- **Repository:** https://github.com/ctodd/atari-gamestation-pro-modding
- **Author:** Chris Miller (GitHub: ctodd)
- **License:** MIT — see LICENSE
- **Purpose:** Tools, documentation, and infrastructure for modding the My Arcade Atari Gamestation Pro game console. Hobby project for learning and fun. No commercial intent.

## What this project is

A developer workspace for:
1. Cross-compiling ARMv7 games and tools for the AGSP device
2. Building and flashing custom firmware (open implementation inspired by Brad_from_the_80s's approach)
3. Visual game testing via Docker + VNC
4. Analyzing and documenting the AGSP's internals

The AGSP is a Rockchip RK3032 ARM Linux device running a MiniGUI/RetroArch frontend. It is NOT an Allwinner device.

## Critical licensing rules — read before making changes

- **Never commit** `firmware/v1.30/Firmware.img`, game ROMs, PCUAE binaries, or any licensed content.
- **Never add `COPY`** instructions to Dockerfiles that copy the above.
- The `.gitignore` protects these paths — do not remove those rules.
- `firmware/custom/` contains our own independently written scripts. It does NOT copy Brad's firmware.
- When describing the firmware hook approach: credit Brad_from_the_80s as inspiration; say the implementation is independently written.
- The `cores/` directory holds `.so` files — these are gitignored. Do not add them to any git commit.

## Key hardware facts

- **SoC:** Rockchip RK3032, 2× Cortex-A7 @ 1.0 GHz, Mali-400 MP1 (ARMv7 hard-float)
- **RAM:** 256 MB DDR3
- **OS:** Linux 4.4.194, squashfs root (read-only), BusyBox ash, SDL2 2.0.7
- **Display:** DRM/KMS (MiniGUI uses `libdrm.so.2`, not SDL2 or X11)
- **Frontend binary:** `/usr/bin/game` (MiniGUI 3.2, closed source, requires `libdrm.so.2` + `libminigui_ths-3.2.so.0`)
- **Games database:** `/usr/local/share/minigui/res/db/games.db`, table `tbl_game`
- **ROM path:** `{timer}/{game}{suffix}` from `tbl_game` columns
- **Init:** BusyBox init → `/etc/inittab` → `rcS` runs all `S??*` → `S48sdcard_hook` (ours) → `S49launcher` → game
- **SSH:** dropbear is already in the firmware; starts at boot; needs network module to be useful
- **Rootfs partition:** exactly 74 MB (77,594,624 bytes) — full to the byte. Almost no room to add to squashfs.

## Confirmed init injection point

```
/etc/init.d/S48sdcard_hook   ← our hook (slot is free in stock firmware)
/etc/init.d/S49launcher      ← starts the game (do not modify)
```

## Key paths in this repo

| Path | What it is |
|---|---|
| `Dockerfile` | Dev container (cross-compiler, dasm, wasmtime, cc65, Rust/Zig) |
| `Dockerfile.display` | Display container (adds Xvfb + noVNC + Stella + RetroArch) |
| `Makefile` | All workflow commands — `make help` lists them |
| `DEVELOPER.md` | End-to-end developer setup walkthrough |
| `scripts/setup.sh` | One-time setup script (run `bash scripts/setup.sh`) |
| `scripts/start-display.sh` | Display container entrypoint — Xvfb, x11vnc, RetroArch config |
| `firmware/custom/scripts/` | Our SD card hook scripts (mount_sd_hook.sh, startup.sh, gen_games_ini.sh) |
| `firmware/v1.30/squashfs-root/` | Extracted rootfs — do not commit, gitignored |
| `cores/arm32-device/` | ARM32 libretro cores for the physical device |
| `cores/arm64/` | arm64 libretro cores for the display container |
| `src/hero-smash/` | Hero Smash — reference libretro core game (C, 1280×720, two-player) |

## Game development

Read `docs/game-dev-guide.md` before starting any game. It covers:
- Libretro core development (C) — the approach used for all AGSP games
- batari Basic (2600) and 7800basic ROM development
- Build targets (`make hero-smash`, `make hero-smash-display`, etc.)
- How to copy a built core to the display container for testing
- games.ini integration for the native AGSP menu
- Performance budget and checklist for the A7 CPU

The working reference implementation is `src/hero-smash/hero_smash_libretro.c` — a complete two-player libretro core at 1280×720 RGB565 with flicker-free rendering, drunk-movement mechanics, software audio synthesis, and full games.ini deployment notes.

For rendering-specific notes (flicker causes, RGB565 tradeoffs, drunk noise design, display pipeline), see `docs/hero-smash-dev-notes.md`.

## Container architecture

| Container | Image tag | Use for |
|---|---|---|
| Dev | `agsp-dev` | Cross-compilation, firmware analysis, ROM building — headless |
| Display | `agsp-dev-display` | Visual game testing via VNC — includes Xvfb, Stella, RetroArch |

ARM32 binaries from cross-compilation run natively in both containers — the arm64 Linux kernel supports AArch32 compatibility mode. No QEMU needed.

## Display container specifics

- **VNC password:** generated randomly at startup, shown in startup banner. Never hardcoded. Override: `VNC_PASSWORD=mypass make display`.
- **Audio:** `SDL_AUDIODRIVER=dummy` is a Docker `ENV` (not just a shell export) so every process inherits it. `audio_driver = "sdl2"` in RetroArch config. SDL2 dummy provides silent audio callback for correct game timing. `audio_mute_enable = true`.
- **Game speed:** driven by audio sync to SDL2 dummy backend → runs at core's native rate (stella2014 NTSC ≈ 59.92 fps). If games still run fast, verify `echo $SDL_AUDIODRIVER` returns `dummy` in the shell launching RetroArch. If blank, `make rebuild-display` is required.
- **Clipboard in xterm (macOS/TigerVNC):** enable bidirectional clipboard in TigerVNC Preferences, then `Cmd+V` is intercepted by TigerVNC and injected as clipboard content. Mac has no Insert key — X11's `Shift+Insert` does not apply. Right-click in xterm shows the xterm option menu (not paste).
- **Rebuild after script changes:** always use `make rebuild-display` (forces `--no-cache`) to avoid Docker cache trapping old scripts.
- **Terminal app (yaft) in container:** yaft requires `/dev/fb0` which does not exist in the Docker display container. yaft is for the physical AGSP device only. Use `xterm` in the container.
- **Window manager:** Openbox is running. Right-click the desktop for the app menu. If focus is lost, right-click → New Terminal.

## Style conventions for this project

- Shell scripts: BusyBox ash compatible (no bash-isms) for scripts that run on the device; bash is fine for macOS host scripts
- Makefile: use `$(COMPOSE) run --rm dev sh -c '...'` pattern for container commands
- Documentation: plain Markdown, no emojis, no decorative headers
- When documenting a command: show the exact command, not a description of it
- Do not add warranty disclaimers to code comments — the LICENSE covers it
- Commit messages: `type(scope): description` format; body explains the why

## Open TODOs (as of Dec 5, 2026)

- [ ] Complete `gen_games_ini.sh` SQL query — verify `class_type` encoding for Atari tabs
- [ ] Build `r8152.ko` for Linux 4.4.194 + RK3032 to enable USB Ethernet
- [ ] Test USB gadget networking on rear USB-C (check `/sys/class/udc` over UART)
- [ ] Flash custom firmware and test first boot with SD card hook
- [ ] Solder UART header and confirm U-Boot access
- [ ] Investigate Mali DRM rendering — does `game` binary use Mali via dlopen at runtime?
- [ ] Verify rootfs space recovery: remove `gbqq1.wav`, `Scrolling.gif`, `legal.jpg`, `stella_libretro.so`

## Agents working on this project

This project was developed with Kiro (AI-assisted development). Kiro sessions contributed:
- Project structure and directory organization
- Docker container design and toolchain setup
- Firmware analysis and rootfs investigation
- Documentation across all docs/ files
- Custom firmware hook scripts
- Security analysis and mount strategy

When making changes, check `git log --oneline` for recent context. The commit history is the authoritative record of what has been done and why.
