# firmware/v1.30/driver — Windows RockUSB Driver Package

This directory holds the **Windows RockUSB driver** that ships inside the
official My Arcade firmware v1.30 zip.

**Not tracked in git** — closed-source, redistributed only as part of the
official firmware package.

## How to populate

1. Download the official firmware zip from:
   <https://myarcade.com/pages/atari-gamestation-firmware-upgrade-to-v-1-3-only>
2. Extract the zip.
3. Copy the **`1. Driver/`** subdirectory contents into this directory.

## Linux / macOS

The Windows driver is not needed on Linux or macOS.
Use **rkdeveloptool** instead to communicate with the device in Maskrom/Loader
mode — no driver installation required.

See `docs/usb-and-networking.md` and the Makefile for rkdeveloptool usage.
