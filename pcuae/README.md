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

## macOS: attempting extraction without Windows

The `.exe` files are NSIS installers. You can attempt extraction with 7-Zip:

```sh
# Install 7-Zip via Homebrew if needed
brew install p7zip

# Attempt extraction
7z x pcuae-v*.exe -o ./pcuae-extracted/
7z x agsp-boot-files-for-on-the-sdcard-setup.exe -o ./pcuae-boot-extracted/
```

NSIS and InnoSetup extractors may also work. Extraction alone may not reproduce a
correctly-structured installation — verify the layout against the Windows installer
output before using.

## See also

- `docs/modding-guide.md` — PCUAE section with detailed install and usage notes
- `firmware/custom/` — our equivalent `startup.sh` hook implementation
