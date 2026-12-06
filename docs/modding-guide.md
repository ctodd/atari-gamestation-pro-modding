# Atari Gamestation Pro Modding Guide

Dec 5, 2026 · @Chris Miller

## Summary

The Atari Gamestation Pro (AGSP) is a Rockchip RK3032 ARM Linux box running a vendor-modified RetroArch. It is not an Allwinner device like Retro Games Ltd's THEC64/THEA500 family. Brad\_from\_the\_80s' custom firmware (1.30c) is not paywalled: it was posted as a free attachment on the AtariAge forum on February 13, 2024. A free forum account may be needed to download it, and there is no source repository.

- **Hardware:** RK3032 (2× Cortex-A7 @ 1.0 GHz, Mali-400 MP1), 256 MB DDR3, about 256 MB SPI NAND, Linux 4.4.194 with a squashfs root, BusyBox, and an old RetroArch with stock libretro cores. Its closest relative is the Atari 2600+/7800+ (Rockchip RK3128), not THEC64/THEA500.
- **Custom firmware:** 1.30c mounts `/data` from an exFAT SD card and runs `/agsp/startup.sh` at boot. That one hook enables native-menu game additions, extra cores, PCUAE, and anything else you can script.
- **Your own games:** you are not limited to libretro cores. A custom `game_type` routed in `start_local_sd.sh` can launch any ARMv7 binary. A libretro core is still the best default because RetroArch then handles video, audio, input and save states.
- **Networking:** a USB Ethernet dongle is detected, but no driver binds to it on the stock kernel. The missing piece is a kernel driver, not BusyBox.
- **Kernel modules:** if the kernel supports modules, `insmod` from the SD card works and can't brick the device, because nothing is written to flash.
- **Custom firmware builds:** back up the flash, unpack the Rockchip image, change only the root filesystem (or kernel), and flash single partitions with `rkdeveloptool`.
- **Content:** dump your own carts, use the built-in licensed library and homebrew, and skip preloaded ROM cards.

## Hardware

The AGSP is a Rockchip RK3032 board with 256 MB of RAM, a squashfs Linux root and RetroArch as its only emulation engine.

| Component | Finding | Confidence |
| --- | --- | --- |
| SoC | Rockchip RK3032, 2× Cortex-A7 (ARMv7) @ 1.0 GHz, Mali-400 MP1, NEON | High: boot log reads "Rockchip RK3032 Dongle"; MaskROM enumerates as RK3036 |
| RAM | 256 MB DDR3 (Hynix H5TQ2G63FFR) | High |
| Storage | About 256 MB SPI NAND (Winbond 25N02KV), Rockchip `rkflash` driver | Medium: one post claims a 32 MB NOR chip, too small for the 215 MB image |
| OS | Linux 4.4.194 Rockchip BSP (Linaro GCC 6.3.1, Dec 2023), U-Boot, squashfs root, BusyBox ash, SDL2 2.0.7 | High: UART boot log |
| Software developer | JungleTac Fuzhou; code resembles Arcade1Up firmware | Medium |
| Ports | Rear: USB-C power and HDMI. Front: two USB-C (controllers, USB sticks via adapter). Side: microSD up to 128 GB | High |
| Wireless | Two 2.4 GHz proprietary joysticks. No Wi-Fi or Bluetooth | High |
| Debug | 3-pin UART header, 115200 baud; serial is disabled in the device tree, enable from U-Boot on 1.30c with `fdt set serial0 status okay` then `boot` | High |
| Recovery | Hold the rear button at power-on for MaskROM; if U-Boot is broken, short SPI flash CLK to ground; reflash over USB-C | High |

### Emulator stack

Each game's `game_type` maps to a RetroArch core:

| game\_type | System | Core |
| --- | --- | --- |
| 1 | NES | fceumm |
| 2 | Genesis | genesis\_plus\_gx |
| 3 | SNES | snes9x |
| 4 | GB/GBC/GBA | mgba |
| 5 | Atari 2600 | stella2014 |
| 6 | Atari 7800 | prosystem |
| 9, 10, 11 | Arcade | "Jungle" renamed MAME 2014/2003/2016 forks; only MAME 2003 works reliably |
| 12 | Atari 5200 | atari800 (Altirra BIOS) |
| 13 | Jaguar | virtualjaguar |
| 15 | Atari 2600 paddle games | standalone Stella |
| 16 | PC Engine/TG-16 | mednafen |

The firmware update is a full Rockchip image. `Firmware.img` contains a `data.img` partition with the games and box art.

### Firmware versions

- **1.20:** factory firmware. Minimal SD support, no subfolders.
- **1.30 (My Arcade, 2024):** game instructions, menu navigation, arcade aspect fixes, stereo fix, SD subfolders, `.pce` support, paddle support via an `Atari 2600 Paddle` folder. Flashing is Windows-only officially; `rkdeveloptool` works on Linux.
- **1.30c (Brad\_from\_the\_80s, Feb 13 2024):** community firmware with the SD hook.
- **Firmware\_modified.img (Mr\_T, June 2025):** 1.30c with picture and menu mods plus core updates.

## Relationship to THEC64, THEA500 and the 2600+

The AGSP shares a pattern with Retro Games Ltd's minis, not a chip: ARM Linux, a closed frontend, and a script hook from removable storage. Its closest hardware relative is the Atari 2600+.

| Device | Maker | SoC | RAM / storage | Recovery path |
| --- | --- | --- | --- | --- |
| THEC64 Mini / THEC64 / THEVIC20 | Retro Games Ltd | Allwinner A20 (reported) | 256 MB / NAND | Allwinner FEL + UART |
| THEA500 Mini | Retro Games Ltd | Allwinner H6 | 512 MB / 256 MB NAND | FEL (`sunxi-fel`), UART |
| THE400 Mini | Retro Games Ltd | Allwinner H3 | 256 MB / 128 MB eMMC | Not documented |
| Atari 2600+ / 7800+ | Atari + PLAION | Rockchip RK3128 | 256 MB / 256 MB flash | Rockchip MaskROM |
| Atari Gamestation Pro | My Arcade (JungleTac) | Rockchip RK3032 | 256 MB / \~256 MB SPI NAND | Rockchip MaskROM |

**Shared:** cheap ARM SoCs, vendor Linux 4.x BSPs with BusyBox, closed full-screen frontends (THECarousel; the AGSP's `/usr/bin/game` plus SQLite `games.db`), removable-storage loading, unpopulated UART headers.

**Different:**

- **Flashing tools:** Allwinner uses FEL and `sunxi-fel`; Rockchip uses MaskROM, `rkdeveloptool` and RKDevTool.
- **Emulators:** Retro Games units use their own tuned emulators; the AGSP uses generic RetroArch cores, so adding systems is easier.
- **Updates:** Retro Games units take signed USB updates; AGSP updates are raw Rockchip images, which is why modified images flash easily.

**Why PCUAE could be ported:** PCUAE is mostly prebuilt ARM userland (VICE, Hatari, ZEsarUX, RetroArch) plus menus and shell scripts. It only needs a boot hook. Brad's `startup.sh` provides that hook on the AGSP, and the ARMv7 2600+ build could be reused.

## Brad\_from\_the\_80s custom firmware (1.30c)

1.30c is a patched copy of official 1.30 that moves `/data` to an exFAT SD card and runs a root shell script at boot. It is free but closed: forum attachments only, no repository, no licence file.

**Author:** AtariAge member Brad\_from\_the\_80s, who released the same style of firmware for the AtGames Flashback 9/9 Gold, Flashback X, Flashback 50th Anniversary and Flashback 12.

**Distribution:** posted Feb 13, 2024 in [AtariAge topic 361263](https://forums.atariage.com/topic/361263-custom-firmware-for-atari-gamestation-pro/) as `Firmware-c.img` (215.5 MB), `agsp.zip`, `game_type.txt`, `class_type.txt` and a CSV of `tbl_game`. Downloads passed 1,100. GenXGrownUp's YouTube tutorial (nQrVdZJ1d0M) links to the same thread.

### What it does

1. **Activation:** `/agsp/mount_sd.ini` on an exFAT card (FAT32 not supported). First boot copies internal `/data` (games, art, `games.db`) to the card in about 40 s, then remounts `/data` from the card.
2. **`startup.sh` hook:** runs on every boot in BusyBox ash. Generates `/data/games.ini` from `games.db` if missing; when `update_db=1`, re-imports the ini into the database with `ini2gamedb`.
3. **Native-menu entries:** each `[RomName]` section sets `display_name`, `suffix`, `class_type` (menu tab), `game_type` (core), `timer` (the ROM path), `about`, `controls`, `players`, `save`, `vertical`. Art: `.png` box, `.jpg` screenshot, `_title.png` banner.
4. **Launch script on SD:** `start_local_sd.sh` lives in `/data`, so unused `game_type` IDs can route to new cores or programs. Legacy `runme.sh` is still sourced.
5. **`dump_retro` flag:** extracts the RetroArch binary and cores to the card.
6. **Fallback:** delete `games.ini`, `games.db`, `/data` or `/agsp` to step back to stock behaviour.

The UI and RetroArch are stock. A replacement UI was discussed but never released.

### GPL and licensing

- The device ships GPLv2 software (Linux, BusyBox), GPLv3 RetroArch, and GPLv2 cores. snes9x and Genesis Plus GX carry non-commercial licences, which libretro said in 2014 bars their use in commercial products.
- My Arcade has not released source for any of its devices, per AtariAge users. A written GPL source request is legitimate.
- Brad's image redistributes My Arcade's proprietary frontend and licensed game data. That, more than GPL, explains why it lives only as a forum attachment.
- **Alternatives:** stay on stock 1.30 with SD folders, or build your own equivalent hook (see Building a custom firmware).

## Customization and extension

Most extension work happens on the SD card once 1.30c is flashed. The flash only needs to change once.

### Software tiers

1. **Stock 1.30 SD loading:** exFAT card with `Games/<System>` folders; choose "Micro" at the prompt. Supports `.a26/.a52/.a78`, NES, SNES, Genesis, GB/GBA, `.pce` and MAME 2003 zips. No box art.
2. **1.30c native-menu integration:** edit `games.ini`, or use big\_guitar's GSP Games Windows manager (0.53–0.70), which edits `games.db` and adds trigger records for custom cores. [AGSP Scraper](https://ags.wisestwaffle.dev/) (devintyler, open-source Rust/Tauri, Windows only) fetches art from ScreenScraper and SteamGridDB in the GSP's formats.
3. **Extra systems by script:** put armv7hf `*_libretro.so` cores in `/sdcard/cores`, configs in `/sdcard/racfg`, and route them via `runme.sh` or triggers. Proven: Atari 800/XE, Atari ST, ColecoVision, Intellivision, Odyssey 2, and PS1 on GB\_Baker's RetroArch 1.18 build (in-game menu, save states, remaps). Library overrides work with `LD_LIBRARY_PATH=/sdcard/lib:/sdcard/usr/lib`.
4. **PCUAE:** a separate menu and emulator environment booted from USB or SD (see PCUAE section).
5. **Custom image engineering:** see Building a custom firmware.

### Hardware mods

- **UART header:** 3.3 V USB-serial at 115200 baud. The most valuable mod for a developer: U-Boot, kernel log and a root shell.
- **Controllers:** wired or dongle USB pads via USB-C adapters on the front ports. Needed for 5200 keypads and many-button systems.
- **Storage:** exFAT microSD up to 128 GB. Files list in FAT order; use `fatsort`.
- **Not available:** onboard Wi-Fi or Bluetooth. Lightgun support is undocumented.

### Risks

Flashing can brick the unit ("Download Boot Fail" reports). Recovery through MaskROM plus the official image usually works, but one user's unit would not enter MaskROM. Custom firmware ends any practical warranty claim. Keep a backup of `/data`.

## Building custom games

On 1.30c a menu entry can launch any ARMv7 Linux program, not only a libretro core. The constraints are the hardware: a dual Cortex-A7, 256 MB RAM, no network, an old userland.

### How a menu entry launches

The frontend reads a game's row in `games.db` and passes its `game_type` and ROM path (the `timer` field) to `start_local_sd.sh`. On 1.30c that script is on the SD card, so a spare `game_type` can launch your own program:

&#91;embedded content: launch routing · one script, three kinds of target\]

A custom `game_type` can point at a stock core, your own libretro core, or any native binary; the highlighted route is the recommended default.

```sh
# in start_local_sd.sh (variable names may differ; read your copy)
case "$GAME_TYPE" in
  42)  export LD_LIBRARY_PATH=/sdcard/lib:$LD_LIBRARY_PATH
       /sdcard/games/mygame/mygame "$ROM_PATH" ;;
  *)   # existing core routing
esac
```

```ini
[MyGame]
display_name=My Game
class_type=1
game_type=42
timer=/sdcard/games/mygame/level1.dat
players=1
```

When the program exits, the frontend takes over again, so every game needs a quit button.

### Four approaches

| Approach | What you write | Strengths | Costs |
| --- | --- | --- | --- |
| Retro ROM (2600/7800) | batari Basic, 7800basic or 6502 assembly in Atari Dev Studio | No Linux work; runs on stock cores | 1970s constraints; old cores (stella2014, ProSystem) may reject DPC+/CDFJ or new 7800 features |
| Fantasy-console core | Lua scripts for TIC-80, Lutro or a PICO-8-style core | Cross-compile one core, then only write scripts | Bound to that engine's limits |
| Own libretro core (recommended) | C or Zig implementing `retro_run()`, `video_cb()`, `input_cb()` | RetroArch handles video, audio, input mapping, save states; test at full speed in desktop RetroArch; also runs in PCUAE | Must fit the libretro API |
| Native binary | SDL2 app, or raw `/dev/fb0` plus `/dev/input` (static Go or Rust possible) | Full control; good for launchers, tools, a replacement frontend | You handle video backend, ALSA audio, joystick mapping and clean exit |

### Native-route constraints

- **glibc:** the firmware was built with Linaro GCC 6.3.1. Use the unpacked rootfs as your sysroot, link fully statically, or target an older glibc with `cargo zigbuild --target armv7-unknown-linux-gnueabihf.2.24`.
- **Graphics:** a usable Mali-400 GLES2 driver is unconfirmed. PCUAE draws through `/dev/fb0`, so plan on software-rendered 2D. Use `dump_retro` to see which video driver RetroArch uses.
- **Memory:** the frontend may stay resident; budget well under 200 MB. Godot, Electron, Chromium and browser stacks are out; raylib or a software renderer fit.
- **Dev loop:** solder the UART for a shell; have `startup.sh` copy new builds from a USB stick at boot.

### Retro homebrew pipeline

[Atari Dev Studio](https://github.com/chunkypixel/atari-dev-studio) (VS Code) bundles batari Basic, 7800basic, dasm, Stella and A7800. For the 5200, use cc65's `atari5200` target. Output `.a26` or `.a78` (with a correct A78 header), copy to `Games/Atari 2600` or similar, and add a `games.ini` entry (`class_type=1`, `game_type=5` for 2600) plus three images. AtariAge's homebrew, batari Basic and 7800 forums are the main communities.

## Finding ROMs legally

The defensible sources are your own carts, the device's built-in licensed library, and homebrew released by its authors.

- **Dump your own carts:** INLretro or the open-source cart reader (OSCR) with Atari adapters. In the US, an archival copy of software you own is defensible; downloading a copy, even of a game you own, is not.
- **Built-in library:** 138 Atari titles plus 63 bonus games (201 total). 1.30c copies them to your SD card.
- **Atari Vault:** retired in Nov 2022; its unencrypted ROMs can be extracted (about 82 2600, 16 5200, 12 arcade), but EULA terms apply. Atari 50's ROMs are encrypted; extracting them may count as DRM circumvention under DMCA §1201. Avoid it.
- **Homebrew:** many AtariAge homebrews are sold on cart or released free by their authors.
- **Atari 2600+ ecosystem:** new licensed carts can be dumped with your own hardware.
- **RetroMiniStore "Gamestation Pro Library" ($85):** a preloaded microSD with full Atari, Nintendo, Sega and MAME sets. Calling it "free downloadable content" doesn't make commercial ROMs free. Don't buy it; anything it does technically is a folder copy.

These notes are US-centric and not legal advice.

## PCUAE and the mod paradigm

PCUAE flashes nothing: it runs from SD or USB through the 1.30c `startup.sh` hook, and pulling the card returns the AGSP to stock.

**What it is:** Project Carousel USB Adventure Edition, by spannernick (Spanner) and Wizart. A boot menu plus "modes": C64/VICE, Amiga, Atari ST, DOS, SNES, Sega, PSX, ZX Spectrum, RetroArch and Atari 8-bit, with a `START-MY-OWN-GAME` drop folder and a themed AGSP menu. No KODI mode is confirmed on the AGSP.

**Versions:** AGSP support arrived in v4.4–4.5 (2024). The site lists v6.1.0 AGSP Edition (2 GB) and SD boot files (166 MB); [GitHub](https://github.com/CommodoreOS/PCUAE/releases) shows v7.0.0 with an AGSP extension pack (1.66 GB, July 2026).

**Install:**

1. Install PCUAE AGSP Edition to a USB stick or SD card with the Windows setup `.exe`. Verify SHA-256 hashes and run it in a VM; it trips antivirus warnings.
2. Run `agsp-boot-files-for-on-the-sdcard-setup.exe` targeting an exFAT microSD. This always goes on the SD card.
3. Boot with the card (and USB stick, via USB-C adapter) inserted, then choose Storage or SD Card.

**Licence:** free for non-commercial use, not open source.

### Approaches compared

| Approach | What changes | Pros | Cons |
| --- | --- | --- | --- |
| Stock 1.30 + SD folders | Nothing | Zero risk | Folder browsing, few systems, no art |
| Brad 1.30c + tools | One reflash | Native menu, root hook, reversible by removing the card | Closed binary, Windows-centric tools |
| Scripted cores / RetroArch 1.18 | SD files only | More systems, modern RetroArch | Manual configs, weak CPU |
| PCUAE | SD/USB files only | Polished multi-mode environment | Huge Windows installers, non-OSS, replaces the AGSP UI |
| Custom image / UART / hardware | Flash, soldering | Full control and debugging | Brick risk (recoverable), no vendor source |

## Adding networking

No working network setup on the AGSP has been confirmed. The blocker is the kernel driver, not BusyBox. On [AtariAge](https://forums.atariage.com/topic/354966-gamestation-pro/page/46/), GB\_Baker connected a USB OTG hub with a Realtek Ethernet adapter: the hub worked, but `ip` and `ifconfig` showed only `lo`, and the driver question was never resolved.

### Three layers, in order

1. **Kernel driver (the hard part).** The dongle's chipset needs a driver (`r8152` for Realtek, `asix`, `cdc_ether`), built in or as a module. If modules are enabled, build them out of tree against Rockchip's public 4.4 BSP and `insmod` them from SD. If modules are disabled, you need a new kernel (see next sections).
2. **Userland (probably fine).** Check `busybox --list` for `ip`, `ifconfig`, `udhcpc`, `telnetd`, `nc`. If anything is missing, run a static armv7 BusyBox from the SD card rather than replacing the system copy on the read-only squashfs. For SSH, start a static `dropbear` from `startup.sh`.
3. **Wi-Fi extras.** `cfg80211`/`mac80211`, the driver, firmware blobs (via `firmware_class.path` or a bind mount, since `/lib/firmware` is read-only), `wpa_supplicant` and its config. Get wired Ethernet working first.

### Alternative: USB Ethernet gadget over the USB-C cable

Rockchip BSP kernels often include USB gadget support, and the rear USB-C port already works in device mode for flashing. If `/sys/class/udc` lists a controller and the config has `USB_CONFIGFS` plus ECM or RNDIS, `startup.sh` can set up a gadget so a PC sees the AGSP as a network adapter. That gives SSH and `scp` without any dongle. This is unconfirmed on the AGSP.

If networking fails entirely, an SDWire board can share the SD card with a native Linux PC (it did not work under WSL2).

### Diagnostics over UART

```sh
uname -a
gunzip -c /proc/config.gz | grep -E 'MODULES=|USB_NET|R8152|ASIX|CDC_ETHER|CFG80211|USB_CONFIGFS|USB_F_RNDIS|USB_F_ECM|OVERLAY_FS|IKCONFIG'
ls /proc/modules /lib/modules/$(uname -r) 2>/dev/null
lsmod; ls /sys/class/net /sys/class/udc
dmesg | tail -30   # right after plugging in the dongle
busybox --list | tr '\n' ' '
```

## Terminal app and kernel modules from SD

Both can run entirely from the SD card. Loading modules this way cannot brick the device, because nothing is written to flash.

### A terminal as a menu app

Route a spare `game_type` to a framebuffer terminal emulator running `/bin/sh`: an SDL2 port of `st` from the Miyoo/RG35XX scene, or `fbterm`, cross-compiled for armv7hf. Plug a USB keyboard into a front port via a USB-C adapter and confirm in `dmesg` that it's detected.

- A kernel crash freezes this terminal too, so UART remains the debugging lifeline.
- Day-one fallback: have `startup.sh` log `dmesg` and command output to the card and read it on a PC.

### Loading modules from the SD card

```sh
insmod /sdcard/modules/mii.ko
insmod /sdcard/modules/usbnet.ko
insmod /sdcard/modules/r8152.ko
```

Load in dependency order. `modprobe` needs `modules.dep` under `/lib/modules` on the read-only root; bind-mount an SD directory there (if it exists) or use overlayfs if the kernel has it. A bad module can oops or panic the kernel; reboot without the card to return to stock.

**Matching requirements:**

- **Modules enabled:** `/proc/modules` must exist; otherwise `CONFIG_MODULES=n` and you need a new kernel.
- **Version magic:** must match `uname -r`, SMP/preempt flags and ARMv7; with `CONFIG_MODVERSIONS`, symbol CRCs too.
- **Kernel config:** from `/proc/config.gz`, or `scripts/extract-ikconfig` on a dumped boot partition. Without it, expect crash-and-retry cycles (harmless but slow).
- **Source and compiler:** Rockchip's `develop-4.4` kernel near 4.4.194, Linaro GCC 6.x.
- **Signing:** `CONFIG_MODULE_SIG_FORCE` is unlikely on a Rockchip BSP, but check.

### Testing a kernel without flashing

On 1.30c you can interrupt U-Boot over UART. If that U-Boot build has `mmc` and `fatload`/`load` (check `help`), load a kernel and device tree from SD into RAM and boot them for one session. This is how to test a kernel with networking or overlayfs built in. Whether it works depends on My Arcade's U-Boot build.

## Building a custom firmware

Make one small change to flash (a boot hook, serial, overlayfs) and keep everything else on the SD card. Brad_from_the_80s showed this design works on the AGSP.

### Pipeline

1. **Back up.** In MaskROM, run `rkdeveloptool ppt` for the partition table and `rkdeveloptool rl 0 <total_sectors> full.bin` to dump the whole flash. Keep the official 1.30 `Firmware.img`.
2. **Unpack.** `rkImageMaker -unpack` gives `update.img`; `afptool -unpack` gives partition images and `parameter.txt`. Or slice partitions from your dump using the `ppt` offsets.
3. **Identify partitions.** Typically loader/U-Boot/trust (never touch), `boot`, `resource` or device tree, squashfs `rootfs`, and `data`. Confirm names in `parameter.txt`.
4. **Modify the rootfs.** Run `unsquashfs -s` first to record compression and block size. Extract, edit (init hook, `dropbear`, modules, network script), rebuild with `mksquashfs` using the same settings, and confirm it fits the partition.
5. **Optionally modify kernel or device tree.** Decompile with `dtc`, set serial0 status to `"okay"`, recompile. Repack with `unpack_bootimg`/`mkbootimg` for Android-style boot images or `resource_tool` for the resource partition.
6. **Flash only what changed.** `rkdeveloptool wl <start_sector> rootfs-new.img` writes one partition and leaves the loader alone.
7. **Recover if needed.** MaskROM, then write back the saved partition or the official image.

### Practical notes

- Build environment: Linux or Docker with squashfs-tools, `rkdeveloptool`, `dtc`, `afptool`/`rkImageMaker`, and a Linaro GCC 6.x cross-toolchain. Script it in a Makefile under git so every image is reproducible.
- With overlayfs in the kernel, a writable SD directory can sit over the read-only root, so later changes need no reflash.
- Rockchip's BSP stands in for the missing vendor source. A GPL source request to My Arcade could provide the real tree.

## Recommended path

- [ ] Back up the full flash with `rkdeveloptool` and keep the official 1.30 image
- [ ] Solder the UART header and confirm the U-Boot serial trick
- [ ] Flash 1.30c and keep `/agsp` and `games.ini` under git on a PC
- [ ] Run the diagnostics: `/proc/modules`, `/proc/config.gz`, `uname -a`, `/sys/class/udc`
- [ ] Choose a networking route: built-in driver, module from SD, USB gadget, or new kernel
- [ ] Build one game as a libretro core, tested in desktop RetroArch, then on the device via a custom `game_type`
- [ ] Try PCUAE on a second SD card
- [ ] Send My Arcade a written GPL source request

## Caveats

- Hardware details come from community teardowns and boot logs; the flash chip identity is disputed.
- Whether AtariAge requires a free login for attachments was not verified.
- PCUAE needing 1.30c is inferred from the author's description of the boot hook.
- A usable GPU driver, USB gadget support, module support and U-Boot SD loading are all unconfirmed on the AGSP until checked over UART.
- PCUAE and community tools ship as Windows executables from forums; treat them as untrusted code.

## Sources

- [AtariAge: Custom firmware for Atari Gamestation Pro](https://forums.atariage.com/topic/361263-custom-firmware-for-atari-gamestation-pro/)
- [AtariAge: Gamestation Pro thread, page 46 (Ethernet attempt)](https://forums.atariage.com/topic/354966-gamestation-pro/page/46/)
- [AtariAge: bricked GSP recovery](https://forums.atariage.com/topic/358872-may-have-accidentally-bricked-my-atari-gamestation-pro-how-to-fix/)
- [TCRF: Atari Gamestation Pro](https://tcrf.net/Atari_Gamestation_Pro)
- [4096kb teardown](https://4096kb.gay/posts/myarcadedoom)
- [My Arcade firmware 1.30](https://myarcade.com/pages/atari-gamestation-firmware-upgrade-to-v-1-3-only)
- [PCUAE AGSP Edition](https://projectcarouselusb.eu/pcuae-agsp-edition/) and [PCUAE releases](https://github.com/CommodoreOS/PCUAE/releases)
- [AGSP Scraper](https://ags.wisestwaffle.dev/) ([source](https://github.com/devintyler/ags-scraper))
- [Atari Dev Studio](https://github.com/chunkypixel/atari-dev-studio)
- [libretro licences](https://docs.libretro.com/development/licenses/) and [core development](https://docs.libretro.com/development/cores/developing-cores/)
- [Rockchip rkdeveloptool](https://opensource.rock-chips.com/wiki_Rkdeveloptool)
- [RetroMiniStore library listing](https://www.retroministore.com/product/atari-gamestation-pro-library-add-thousands-of-games-to-your-system/)
