# firmware/v1.30/updater — Windows Firmware Updater GUI

This directory holds the **My Arcade Windows firmware updater** application
that ships inside the official firmware v1.30 zip.

**Not tracked in git** — closed-source Windows binary, redistributed only as
part of the official firmware package.

## How to populate

1. Download the official firmware zip from:
   <https://myarcade.com/pages/atari-gamestation-firmware-upgrade-to-v-1-3-only>
2. Extract the zip.
3. Copy the **`2. Firmware Updater/`** subdirectory contents into this directory.

## Linux / macOS

The Windows updater is not needed on Linux or macOS.
Use **rkdeveloptool** instead to flash `Firmware.img` and `Loader.bin` directly
— see the Makefile targets (`make firmware-flash`) and `docs/usb-and-networking.md`.
