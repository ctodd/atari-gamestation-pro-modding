# PCUAE — Download Instructions

> **License warning:** PCUAE uses a custom "free for non-commercial use, NOT to SELL" license.
> The `.exe` installer files are NOT tracked in git — binary redistribution is not permitted.

## What is PCUAE?

Project Carousel USB Adventure Edition (PCUAE), by spannernick (Spanner) and Wizart.
A multi-system emulation environment that runs from SD card or USB stick via the 1.30c
`startup.sh` boot hook, with no changes to the device's flash.

It adds a boot menu with modes for C64/VICE, Amiga, Atari ST, DOS, SNES, Sega, PSX,
ZX Spectrum, RetroArch, and Atari 8-bit, plus a `START-MY-OWN-GAME` drop folder and a
themed AGSP menu. Pulling the card or USB stick returns the device to stock.

## Download locations

| Source | URL |
|--------|-----|
| Official site | https://projectcarouselusb.eu/pcuae-agsp-edition/ |
| GitHub releases | https://github.com/CommodoreOS/PCUAE/releases |

**Current version:** v7.0.0 — AGSP extension pack (1.66 GB, July 2026).
v6.1.0 (SD boot files 166 MB + main installer) is also available.

Always verify SHA-256 hashes listed on the
[GitHub release page](https://github.com/CommodoreOS/PCUAE/releases) before running.

## Files needed

| File | Purpose |
|------|---------|
| `pcuae-v*.exe` | Main PCUAE installer — installs PCUAE to USB stick or SD card |
| `agsp-boot-files-for-on-the-sdcard-setup.exe` | SD card boot files — always goes on the SD card |

After downloading, place the files in this directory (`pcuae/`). Git will ignore them.

## Prerequisites

PCUAE requires **Brad's custom firmware 1.30c** as a prerequisite. That firmware provides
the `startup.sh` hook PCUAE uses to take over at boot. Our custom firmware reproduction
(`firmware/custom/`) implements an equivalent hook.

## Installation (Windows)

The `.exe` installers require Windows. Use a VM if needed.

1. Run `pcuae-v*.exe` and target a USB stick or SD card.
2. Run `agsp-boot-files-for-on-the-sdcard-setup.exe` targeting an **exFAT** microSD card.
3. Boot the AGSP with the SD card (and USB stick via USB-C adapter) inserted, then choose
   Storage or SD Card at the prompt.

> **Security note:** these installers trip antivirus warnings. Run them in a Windows VM,
> not directly on your host.

## macOS: extraction with unrar (confirmed working)

The `.exe` files are **RAR5 archives** (not NSIS as expected). Use RARLAB's native `unrar`:

```sh
# Download unrar for macOS ARM64 (one-time setup):
curl -sL https://www.rarlab.com/rar/rarmacos-arm64-730b2.tar.gz | tar xz -C /tmp
cp /tmp/rar/unrar /opt/homebrew/bin/unrar   # adds to PATH permanently

# Extract all three files:
cd /path/to/atari-game-station-pro
unrar x -y pcuae/agsp-boot-files-for-on-the-sdcard-setup.exe pcuae/extracted/boot-files/
unrar x -y "pcuae/pcuae-v6.1.0-main-atari-machine-edition-for-atari-gamestation-pro-standalone-setup-1.exe" pcuae/extracted/pcuae-main/
unrar x -y "pcuae/pcuae-v6.1.0-main-atari-machine-edition-for-atari-gamestation-pro-standalone-setup-2.exe" pcuae/extracted/pcuae-part2/
```

> **Note:** `p7zip` and `unrar-free` both fail on RAR5. The official RARLAB `unrar` is required.

## What extraction reveals (v6.1.0)

| Extracted path | Contents |
|---|---|
| `pcuae/extracted/boot-files/PCUAE/bin/yaft` | Framebuffer terminal — ARM32, only requires libc.so.6 ≥ 2.4. We build a fresh copy in `src/terminal/` from the MIT-licensed upstream source. |
| `pcuae/extracted/pcuae-main/.options/pcuae_network/*/backup_modules/*.ko` | Linux kernel modules for networking. **Built for Linux 3.4.39 (THEC64 kernel) — do NOT load on the AGSP's 4.4.194.** See `docs/usb-and-networking.md`. |
| `pcuae/extracted/pcuae-main/.options/boot/pcuae_autoboot/AGSP/PCUAE/scripts/` | AGSP-specific startup scripts showing how PCUAE hooks into the boot process. |
| `pcuae/extracted/pcuae-main/.options/agsp_files/libretro/` | ARM32 RetroArch + libretro cores for AGSP (stella2014, prosystem, fceumm, genesis_plus_gx, etc.) |
| `pcuae/extracted/pcuae-part2/.options/retro_bin/bin/retroarch` | Alternate ARM32 RetroArch binary (EABI4) |
| `pcuae/extracted/pcuae-main/.options/agsp_files/data/games.ini` | Backup games.ini — confirms the exact field format used by AGSP games database |

The extracted content is gitignored (re-run the unrar commands to restore). See `docs/references.md` for all source URLs.
output before using.

## See also

- `docs/modding-guide.md` — PCUAE section with detailed install and usage notes
- `firmware/custom/` — our equivalent `startup.sh` hook implementation
